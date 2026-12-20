const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const msg = require('./fixtures/messages')
const { loginAs } = require('./fixtures/auth')

/**
 * /sanctify and /fireball in the chatterbox.
 *
 * A level 15 member with 100 GP and one easter egg sanctifies a friend from the chatterbox: the room
 * sees it, and Cool Man Eddie tells the friend they've been sanctified in the catbox. Then they
 * fireball the friend: the room sees the fire and the friend gets the WHOOSH message. With no egg
 * left, the next fireball fizzles in public. (The GP, sanctity and rules are in t/302.)
 *
 * Desktop uses the Chatterbox and Messages nodelets; on a phone (E2E_DEMO_DEVICE=mobile) the bottom
 * nav's Chat drawer and Inbox. Users: two throwaway e2e_tmp_* members made and removed by
 * tools/e2e-member.pl (pw "blah").
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const FIRE = /BURSTS INTO FLAMES|CONFLAGRATES|IMMOLATES|slightly singed|EXPLODES INTO PYROTECHNICS|IS LIMNED IN FLAMES/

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
    async close() {
      if (mobile) await demo.click(page.getByRole('button', { name: 'Close chat' }))
    },
    async say(text) {
      await page.locator(mobile ? '.mobile-chat-input' : '#message').fill(text)
      const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
      await demo.click(page.locator(mobile ? '.mobile-chat-send-btn' : '#chatterbox_input_form button[type="submit"]').first())
      return (await reply).json()
    },
    chatter: page.locator(mobile ? '.mobile-chat-list' : '#chatterbox_chatter').first(),
  }
}

test('a member sanctifies and fireballs a friend from the chatterbox', async ({ browser }) => {
  const giver = await demo.actor(browser, 'level 15 member', '#38495e')
  const friend = await demo.actor(browser, 'their friend', '#2f6f8f')
  const n = Date.now() % 1e5 // sign-in takes names up to 20 characters
  const names = { giver: `e2e_tmp_holy${n}`, friend: `e2e_tmp_sfpal${n}` }

  const cleanup = () => demo.shell([giver, friend], `${MEMBER_TOOL} remove ${names.giver} ${names.friend}`,
    'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('sanctify-fireball', [giver, friend], async () => {
    await demo.shell([giver, friend],
      `${MEMBER_TOOL} create ${names.giver} --level 15 --gp 100 --var easter_eggs=1 && ${MEMBER_TOOL} create ${names.friend}`,
      'makes a level 15 member with 100 GP and one easter egg, and their friend',
      { result: (o) => o.trim().split('\n').length + ' members' })
    await Promise.all([loginAs(giver.page, names.giver, 'blah'), loginAs(friend.page, names.friend, 'blah')])
    await msg.setNodelets(friend.page, [msg.NODELETS.messages, msg.NODELETS.chatterbox])
    await Promise.all([giver.page.goto('/'), friend.page.goto('/')]) // warm workers
    const ui = chat(giver)
    await ui.open()

    // 1. /sanctify: the room sees it; Eddie tells the friend.
    await demo.step(giver.page, `types "/sanctify ${names.friend}"`)
    const sanctified = await ui.say(`/sanctify ${names.friend}`)
    expect(sanctified.success, JSON.stringify(sanctified)).toBe(1)
    const blessing = ui.chatter.locator('em', { hasText: `${names.friend} has been SANCTIFIED!` })
    await expect(blessing, 'the room sees the sanctify').toBeVisible({ timeout: 10000 })
    await demo.show(blessing)

    await demo.step(friend.page, 'reloads and reads their messages')
    await friend.page.reload()
    const eddie = (await msg.messageTexts(friend)).filter({ hasText: `sanctified in the catbox by ${names.giver}` })
    await expect(eddie, 'Cool Man Eddie tells the friend').toHaveCount(1, { timeout: 10000 })
    await demo.show(eddie)

    // 2. /fireball: the room sees the fire; the friend gets the WHOOSH message.
    await demo.step(giver.page, `types "/fireball ${names.friend}"`)
    const fireballed = await ui.say(`/fireball ${names.friend}`)
    expect(fireballed.success, JSON.stringify(fireballed)).toBe(1)
    const fire = ui.chatter.locator('em', { hasText: FIRE }).filter({ hasText: names.friend })
    await expect(fire, 'the room sees the fire').toBeVisible({ timeout: 10000 })
    await demo.show(fire)

    await demo.step(friend.page, 'reloads and reads their messages')
    await friend.page.reload()
    const whoosh = (await msg.messageTexts(friend)).filter({ hasText: 'WHOOSH! You feel yourself engulfed in flames!' })
    await expect(whoosh, 'the friend gets the WHOOSH message').toHaveCount(1, { timeout: 10000 })
    await expect(whoosh).toContainText(names.giver)
    await demo.show(whoosh)

    // 3. No egg left: the next fireball fizzles.
    await demo.step(giver.page, 'fireballs again, with no egg left')
    const fizzled = await ui.say(`/fireball ${names.friend}`)
    expect(fizzled.success, JSON.stringify(fizzled)).toBe(1)
    const fizzle = ui.chatter.locator('em', { hasText: `${names.giver}'s fireball fizzles.` })
    await expect(fizzle, 'the fireball fizzles in public').toBeVisible({ timeout: 10000 })
    await demo.show(fizzle)
  }, { cleanup })
})
