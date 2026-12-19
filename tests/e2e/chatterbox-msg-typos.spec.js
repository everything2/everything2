const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const msg = require('./fixtures/messages')
const { loginAs } = require('./fixtures/auth')

/**
 * The chatterbox keeps private messages out of the room.
 *
 * A member mistypes /msg ("/mgs") with something private: the chatterbox holds it back and says
 * why, and their friend's chatterbox never shows it. The same goes for "msg" without the slash.
 * Then an online-only "/msg?" reaches the friend privately.
 *
 * Desktop uses the Chatterbox nodelet; on a phone (E2E_DEMO_DEVICE=mobile) the bottom nav's Chat
 * drawer and Inbox. Users: two throwaway e2e_tmp_* members made and removed by
 * tools/e2e-member.pl (pw "blah").
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

/** The chatterbox controls for this actor's device. */
function chat(actor) {
  const { page } = actor
  const mobile = actor.device === 'mobile'
  return {
    async open() {
      if (!mobile) return page.locator('#chatterbox_chatter').waitFor({ timeout: 10000 })
      await demo.click(page.locator('.mobile-bottom-nav button', { hasText: 'Chat' }))
      await page.locator('.mobile-chat-input').waitFor({ timeout: 10000 })
    },
    async say(text) {
      await page.locator(mobile ? '.mobile-chat-input' : '#message').fill(text)
      const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
      await demo.click(page.locator(mobile ? '.mobile-chat-send-btn' : '#chatterbox_input_form button[type="submit"]').first())
      return (await reply).json()
    },
    chatter: page.locator(mobile ? '.mobile-chat-list' : '#chatterbox_chatter').first(),
    error: page.locator(mobile ? '.mobile-modal-error' : '.chatter-status-message--error'),
  }
}

test('mistyped /msg stays out of the room, and /msg? arrives privately', async ({ browser }) => {
  const member = await demo.actor(browser, 'member', '#38495e')
  const friend = await demo.actor(browser, 'their friend', '#2f6f8f')
  const n = Date.now() % 1e5 // sign-in takes names up to 20 characters
  const names = { member: `e2e_tmp_typo${n}`, friend: `e2e_tmp_tpal${n}` }
  const secret = `my number is 555-01${n}`
  const secret2 = `meet at the usual place ${n}`
  const whisper = `are you around ${n}`
  const hello = `hello room ${n}`

  const cleanup = () => demo.shell([member, friend], `${MEMBER_TOOL} remove ${names.member} ${names.friend}`,
    'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('chatterbox-msg-typos', [member, friend], async () => {
    await demo.shell([member, friend], `${MEMBER_TOOL} create ${names.member} && ${MEMBER_TOOL} create ${names.friend}`,
      'makes two members', { result: (o) => o.trim().split('\n').length + ' members' })
    await Promise.all([loginAs(member.page, names.member, 'blah'), loginAs(friend.page, names.friend, 'blah')])
    // The friend reads their messages in the Messages nodelet
    await msg.setNodelets(friend.page, [msg.NODELETS.messages, msg.NODELETS.chatterbox])
    await Promise.all([member.page.goto('/'), friend.page.goto('/')])
    const ui = chat(member)
    await ui.open()

    // 1. A mistyped /msg is held back, with the reason.
    await demo.step(member.page, `types "/mgs ${names.friend} ${secret}"`)
    expect((await ui.say(`/mgs ${names.friend} ${secret}`)).success).toBe(0)
    await expect(ui.error, 'the chatterbox says it was held back').toContainText('mistyped /msg', { timeout: 10000 })
    await demo.show(ui.error)

    await demo.step(member.page, `types "msg ${names.friend} ..." without the slash`)
    expect((await ui.say(`msg ${names.friend} ${secret2}`)).success).toBe(0)
    await expect(ui.error).toContainText('mistyped /msg', { timeout: 10000 })

    // 2. Ordinary chatter still posts, so the friend's chatterbox has something to show.
    await demo.step(member.page, 'says hello to the room')
    expect((await ui.say(hello)).success).toBe(1)

    // 3. An online-only /msg? reaches the friend privately.
    await demo.step(member.page, `sends "/msg? ${names.friend} ..."`)
    expect((await ui.say(`/msg? ${names.friend} ${whisper}`)).success).toBe(1)

    // 4. The friend: the hello is in the room, the private lines are not; the /msg? is in their messages.
    await demo.step(friend.page, 'reloads the page')
    await friend.page.reload()
    const friendChat = chat(friend)
    await friendChat.open()
    await expect(friendChat.chatter, 'the hello reached the room').toContainText(hello, { timeout: 10000 })
    await expect(friendChat.chatter, 'the mistyped lines did not').not.toContainText(secret)
    await expect(friendChat.chatter).not.toContainText(secret2)
    await expect(friendChat.chatter, 'nor did the /msg?').not.toContainText(whisper)
    await demo.show(friendChat.chatter)
    if (friend.device === 'mobile') await demo.click(friend.page.getByRole('button', { name: 'Close chat' }))

    const inbox = (await msg.messageTexts(friend)).filter({ hasText: whisper })
    await expect(inbox, 'the /msg? arrived privately').toHaveCount(1, { timeout: 10000 })
    await demo.show(inbox)
  }, { cleanup })
})
