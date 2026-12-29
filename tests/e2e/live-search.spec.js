const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAsE2EAdmin } = require('./fixtures/auth')

/**
 * The search box suggests the title that has all the words typed, whatever it starts with (#5167): "node crypt" is
 * enough for The Node Crypt, though dozens of titles have "node" in them.
 *
 * User: e2e_admin, as only admins may open that page. Nothing is made or changed.
 * Watch: `./tools/e2e-demo.sh live-search` (E2E_DEMO_DEVICE=mobile too).
 */
test('the search box finds a page by the words in its title', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 120000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin (admin)', '#38495e')
  const { page } = admin

  await demo.scenario('live-search', [admin], async () => {
    await loginAsE2EAdmin(page)
    const box = page.getByLabel('Search Everything2').first()
    const first = page.locator('.search-bar-suggestion-title').first()

    await demo.step(page, 'types "node cry" in the search box')
    await box.pressSequentially('node cry', { delay: demo.DEMO ? 90 : 0 })
    await expect(first).toHaveText('The Node Crypt', { timeout: 10000 })
    await demo.show(first)

    await demo.step(page, 'opens the suggestion')
    await demo.click(first)
    const heading = page.getByRole('heading', { name: 'The Node Crypt' }).first()
    await expect(heading).toBeVisible({ timeout: 10000 })
    await demo.show(heading)
  })
})
