const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs, loginAsE2EAdmin } = require('./fixtures/auth')

/**
 * Halloween costumes in the chatterbox (#4673).
 *
 * A member buys a costume at The Costume Shop and says hello in the chatterbox. Another member
 * sees the hello from the costume, which still links to the wearer's homenode, and their own
 * line under their own name.
 *
 * Costumes only show in the Halloween period (Oct 25 - Nov 2), so outside it this spec skips.
 * To run it, build dev with "force_halloween_mode": 1 in etc/development-docker.json.
 *
 * Users: two throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah").
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const stamp = () => Date.now() % 1e5 // sign-in takes names up to 20 characters

test('a member in costume shows up by their costume in the chatterbox', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)

  // Is the shop open? (Only in the Halloween period, or with force_halloween_mode.)
  {
    const ctx = await browser.newContext()
    const page = await ctx.newPage()
    await loginAsE2EAdmin(page)
    await page.goto('/title/The%20Costume%20Shop')
    await page.locator('.costume-shop__message').first().waitFor({ timeout: 10000 })
    const closed = await page.locator('.costume-shop__message--closed').isVisible()
    await ctx.close()
    test.skip(closed, 'not the Halloween period: build dev with force_halloween_mode to run this')
  }

  const wearer = await demo.actor(browser, 'member in costume', '#6a3d9a')
  const viewer = await demo.actor(browser, 'another member', '#38495e')
  const n = stamp()
  const names = { wearer: `e2e_tmp_ghost${n}`, viewer: `e2e_tmp_seer${n}` }
  const costume = `Headless Horseman ${n}`
  const hello = `Boo from the hollow ${n}`
  const reply = `Who goes there ${n}`

  const cleanup = () => demo.shell([wearer, viewer], `${MEMBER_TOOL} remove ${names.wearer} ${names.viewer}`,
    'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('halloween-costumes', [wearer, viewer], async () => {
    await demo.shell([wearer, viewer], `${MEMBER_TOOL} create ${names.wearer} --gp 50 && ${MEMBER_TOOL} create ${names.viewer}`,
      'makes two members (one with 50 GP for a costume)', { result: (o) => o.trim().split('\n').length + ' members' })
    await Promise.all([loginAs(wearer.page, names.wearer, 'blah'), loginAs(viewer.page, names.viewer, 'blah')])

    // 1. The wearer buys a costume.
    await wearer.page.goto('/title/The%20Costume%20Shop')
    await demo.step(wearer.page, 'opens The Costume Shop and picks a costume')
    await wearer.page.locator('.costume-shop__input').fill(costume)
    await demo.click(wearer.page.locator('.costume-shop__button'))
    const bought = wearer.page.locator('.costume-shop__success')
    await expect(bought).toContainText(costume, { timeout: 10000 })
    await demo.show(bought)

    // 2. They chatter; the other member answers.
    const say = async (actor, text) => {
      const { page } = actor
      await page.goto('/')
      await page.locator('#chatterbox_chatter').waitFor({ timeout: 10000 })
      await page.locator('#message').fill(text)
      const sent = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
      await demo.click(page.locator('#chatterbox_input_form button[type="submit"]').first())
      expect((await (await sent).json()).success, `${actor.label} chatter sent`).toBeTruthy()
    }
    await demo.step(wearer.page, 'says hello in the chatterbox')
    await say(wearer, hello)
    await demo.step(viewer.page, 'answers in the chatterbox')
    await say(viewer, reply)

    // 3. The other member's chatterbox: the hello is from the costume, linking to the wearer.
    await viewer.page.reload()
    const chatter = viewer.page.locator('#chatterbox_chatter')
    const helloLine = chatter.locator('div, li, p').filter({ hasText: hello }).last()
    await expect(helloLine, 'the hello is in the chatterbox').toBeVisible({ timeout: 10000 })
    const from = helloLine.locator('a', { hasText: costume })
    await expect(from, 'shown by the costume').toHaveCount(1)
    await expect(from, 'linking to the wearer').toHaveAttribute('href', new RegExp(`/user/${names.wearer}$`))
    await expect(helloLine, 'not by their name').not.toContainText(names.wearer)
    await demo.step(viewer.page, 'sees the hello from the costume, linking to the wearer')
    await demo.show(helloLine)

    // Their own line is under their own name (they have no costume).
    const replyLine = chatter.locator('div, li, p').filter({ hasText: reply }).last()
    await expect(replyLine.locator('a', { hasText: names.viewer })).toHaveCount(1)
    await demo.step(viewer.page, 'and their own line under their own name')
    await demo.show(replyLine)
  }, { cleanup })
})
