const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const msg = require('./fixtures/messages')
const { loginAs } = require('./fixtures/auth')

/**
 * Borged and chat-suspended members can still /msg from the chatterbox (#4834).
 *
 * A borged member sees the countdown and still has the chat input. Their public line is
 * refused with a reason that says /msg still works; their /msg reaches a friend, who sees it in
 * their messages, while the refused line never reaches the room. Then the harness swaps the
 * borg for a chat suspension and the member /msgs again.
 *
 * Desktop uses the Chatterbox nodelet; on a phone (E2E_DEMO_DEVICE=mobile) the bottom nav's Chat
 * drawer and Inbox. Users: two throwaway e2e_tmp_* members made and removed by
 * tools/e2e-member.pl (pw "blah").
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const perl = (name, code) => `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${name}", "user"); ${code}'`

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
    input: page.locator(mobile ? '.mobile-chat-input' : '#message'),
    async say(text) {
      await this.input.fill(text)
      const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
      await demo.click(page.locator(mobile ? '.mobile-chat-send-btn' : '#chatterbox_input_form button[type="submit"]').first())
      return (await reply).json()
    },
    chatter: page.locator(mobile ? '.mobile-chat-messages, .mobile-modal-empty' : '#chatterbox_chatter').first(),
    error: page.locator(mobile ? '.mobile-modal-error' : '.chatter-status-message--error'),
    borged: page.locator(mobile ? '.mobile-chat-borged-message' : '.chatter-borg-warning'),
    suspended: page.locator(mobile ? '.mobile-chat-suspended-message' : '.chatter-suspended-notice'),
  }
}

test('borged and chat-suspended members can still /msg from the chatterbox', async ({ browser }) => {
  const member = await demo.actor(browser, 'borged member', '#8a3b3b')
  const friend = await demo.actor(browser, 'their friend', '#38495e')
  const n = Date.now() % 1e5 // sign-in takes names up to 20 characters
  const names = { member: `e2e_tmp_borg${n}`, friend: `e2e_tmp_pal${n}` }
  const roomLine = `hello room ${n}`
  const whisper = `psst from the borg ${n}`
  const whisper2 = `psst while suspended ${n}`

  const cleanup = () => demo.shell([member, friend], `${MEMBER_TOOL} remove ${names.member} ${names.friend}`,
    'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('chatterbox-borged-msg', [member, friend], async () => {
    await demo.shell([member, friend],
      `${MEMBER_TOOL} create ${names.member} --var borged=$(date +%s) --var numborged=1 && ${MEMBER_TOOL} create ${names.friend}`,
      'makes two members, the first one borged', { result: (o) => o.trim().split('\n').length + ' members' })
    await Promise.all([loginAs(member.page, names.member, 'blah'), loginAs(friend.page, names.friend, 'blah')])
    // The friend reads their messages in the Messages nodelet
    await msg.setNodelets(friend.page, [msg.NODELETS.messages, msg.NODELETS.chatterbox])
    await Promise.all([member.page.goto('/'), friend.page.goto('/')])

    // 1. The borged member: countdown, and the input is still there.
    let ui = chat(member)
    await ui.open()
    await expect(ui.borged, 'the chatterbox shows the borg').toContainText('borged', { timeout: 10000 })
    await expect(ui.borged).toContainText('You can still /msg')
    await expect(ui.input, 'and keeps the input').toBeVisible()
    await demo.show(ui.borged)

    // 2. A public line is refused, and says why.
    await demo.step(member.page, 'says hello to the room')
    expect((await ui.say(roomLine)).success).toBe(0)
    await expect(ui.error, 'the line is refused, with the reason').toContainText('You are borged', { timeout: 10000 })
    await expect(ui.error).toContainText('You can still /msg')
    await demo.show(ui.error)

    // 3. A /msg goes through.
    await demo.step(member.page, `sends /msg ${names.friend}`)
    const sent = await ui.say(`/msg ${names.friend} ${whisper}`)
    expect(sent.success, 'the /msg is sent').toBe(1)

    // 4. The friend gets it; the refused line never reached the room.
    await demo.step(friend.page, 'reloads the page')
    await friend.page.reload()
    let inbox = (await msg.messageTexts(friend)).filter({ hasText: whisper })
    await expect(inbox, 'the friend has the message').toHaveCount(1, { timeout: 10000 })
    await demo.show(inbox)
    if (friend.device === 'mobile') await friend.page.keyboard.press('Escape')
    const friendChat = chat(friend)
    if (friend.device !== 'mobile') {
      await friendChat.open()
      await expect(friendChat.chatter, 'the friend\'s chatterbox has loaded').toBeVisible()
      await expect(friendChat.chatter, 'and the refused line is not in it').not.toContainText(roomLine)
      await demo.show(friendChat.chatter)
    }

    // 5. A chat suspension instead of the borg: /msg still works.
    await demo.shell(member, perl(names.member, `my $v = Everything::Settings->of($u); delete $v->{borged}; Everything::Settings->save($u, $v); ` +
      `my $s = $DB->getNode("chat", "sustype"); $DB->sqlInsert("suspension", { suspension_user => $u->{node_id}, suspension_sustype => $s->{node_id} }); print "suspended"`),
      `ends the borg and suspends ${names.member} from public chat`, { result: (o) => o.trim() })
    await demo.step(member.page, 'reloads the page')
    await member.page.reload()
    ui = chat(member)
    await ui.open()
    await expect(ui.suspended, 'the chatterbox shows the suspension').toContainText('You can still /msg', { timeout: 10000 })
    await expect(ui.input).toBeVisible()
    await demo.show(ui.suspended)
    await demo.step(member.page, `sends /msg ${names.friend} again`)
    expect((await ui.say(`/msg ${names.friend} ${whisper2}`)).success, 'the /msg is sent').toBe(1)

    await demo.step(friend.page, 'reloads the page')
    await friend.page.reload()
    inbox = (await msg.messageTexts(friend)).filter({ hasText: whisper2 })
    await expect(inbox, 'the friend has the second message').toHaveCount(1, { timeout: 10000 })
    await demo.show(inbox)
  }, { cleanup })
})
