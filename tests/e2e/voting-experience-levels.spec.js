const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * The Voting/Experience System help page lists the levels a member asks for.
 *
 * It opens on levels 0 to 12 with the member's own level marked. Choosing another range and
 * clicking "Show Levels!" lists just those levels, through the levels API, and a range given in
 * the page's own fstlevel/sndlevel URL parameters opens on that range.
 *
 * User: normaluser3 (pw "blah"). Read-only, so it shares the user safely with other specs.
 * Watch: `./tools/e2e-demo.sh voting-experience-levels`.
 */
const PAGE = '/title/The%20Everything2%20Voting%2FExperience%20System'

test('a member lists the levels they choose on the Voting/Experience System page', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 120000 : 60000)
  const member = await demo.actor(browser, 'normaluser3 (a member)', '#38495e')
  const { page } = member

  await demo.scenario('voting-experience-levels', [member], async () => {
    await loginAs(page, 'normaluser3', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'opens The Everything2 Voting/Experience System')
    await page.goto(PAGE)
    const rows = page.locator('.voting-experience__table tbody tr')
    await expect(rows, 'it lists levels 0 to 12').toHaveCount(13, { timeout: 15000 })
    await expect(rows.first().locator('td').first()).toHaveText('0')
    await expect(page.locator('.voting-experience__row--user-level'), 'with their own level marked').toHaveCount(1)
    await demo.show(page.locator('.voting-experience__table'))

    await demo.step(page, 'asks for levels 95 to 105 and clicks "Show Levels!"')
    const inputs = page.locator('.voting-experience__input')
    await inputs.nth(0).fill('95')
    await inputs.nth(1).fill('105')
    await demo.click(page.getByRole('button', { name: 'Show Levels!' }))
    await expect(rows, 'it lists those eleven levels').toHaveCount(11, { timeout: 10000 })
    await expect(rows.first().locator('td').first()).toHaveText('95')
    await expect(rows.last().locator('td').nth(1), 'up into the Transcendent levels').toHaveText('Transcendent')
    await demo.show(page.locator('.voting-experience__table'))

    await demo.step(page, 'opens the page with levels 3 to 8 in the address')
    await page.goto(`${PAGE}?fstlevel=3&sndlevel=8`)
    await expect(rows, 'it opens on those six levels').toHaveCount(6, { timeout: 15000 })
    await expect(rows.first().locator('td').first()).toHaveText('3')
    await demo.show(page.locator('.voting-experience__table'))
  })
})
