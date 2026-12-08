const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member reads Site Trajectory: the last five years, then all the way back to 1999.
 *
 * A signed-out visitor is asked to sign in instead, on both Site Trajectory pages.
 *
 * normaluser20 (pw "blah"). No fixtures: the report counts whatever is in the dev site.
 * Watch: `./tools/e2e-demo.sh site-trajectory`.
 */
test('a member reads Site Trajectory back to 1999', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser20 (a member)', '#38495e')
  const { page } = member
  const now = new Date()
  const year = now.getUTCFullYear()
  const month = now.getUTCMonth() + 1

  await demo.scenario('site-trajectory', [member], async () => {
    await loginAs(page, 'normaluser20', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'opens Site Trajectory')
    await page.goto('/title/Site%20Trajectory')
    const rows = page.locator('.site-trajectory__table tbody tr')
    await expect(rows).toHaveCount(5 * 12 + month, { timeout: 10000 })
    await expect(rows.first()).toContainText(`${month}/${year}`)
    await demo.show(rows.first())

    await demo.step(page, 'reports back to 1999')
    await page.locator('.site-trajectory__select').selectOption('1999', { timeout: 10000 })
    await expect(rows).toHaveCount((year - 1999) * 12 + month, { timeout: 10000 })
    await expect(rows.last()).toContainText('1/1999')
    await demo.show(rows.last())

    await demo.step(page, 'goes back to just this year')
    await page.locator('.site-trajectory__select').selectOption(String(year), { timeout: 10000 })
    await expect(rows).toHaveCount(month, { timeout: 10000 })
    await demo.show(rows.first())
  })
})

test('a signed-out visitor is asked to sign in', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const visitor = await demo.actor(browser, 'a signed-out visitor', '#2f6f8f')
  const { page } = visitor

  await demo.scenario('site-trajectory-guest', [visitor], async () => {
    await page.goto('/') // warm worker, the way visitors arrive

    for (const title of ['Site Trajectory', 'Site Trajectory 2']) {
      await demo.step(page, `opens ${title}`)
      await page.goto(`/title/${encodeURIComponent(title)}`)
      const report = page.locator('.site-trajectory')
      await expect(report).toHaveText('Sign in to view Site Trajectory.', { timeout: 10000 })
      await demo.show(report)
    }

    await demo.step(page, 'follows the Sign in link')
    await demo.click(page.locator('.site-trajectory').getByRole('link', { name: 'Sign in' }))
    await expect(page).toHaveURL(/\/title\/Login/i, { timeout: 10000 })
    const password = page.locator('.login-page input[type="password"]')
    await expect(password).toBeVisible({ timeout: 10000 })
    await demo.show(password)
  })
})
