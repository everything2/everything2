// A page that couldn't get its data says so (it used to look as if there was nothing to show)
const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

test.setTimeout(demo.DEMO ? 120000 : 60000)

test('a page says when it could not load', async ({ browser }) => {
  const member = await demo.actor(browser, 'normaluser25', '#38495e')
  await demo.scenario('failed-load', [member], async () => {
    const { page } = member
    await loginAs(page, 'normaluser25', 'blah')

    await demo.step(page, 'the connection drops while Popular Registries loads')
    await page.route('**/api/popular_registries*', (route) => route.abort())
    await page.goto('/title/Popular%20Registries')
    const message = page.getByRole('alert').filter({ hasText: 'Could not load this page. Please try again.' })
    await expect(message).toBeVisible({ timeout: 10000 })
    await demo.show(message)

    await demo.step(page, 'reloads the page once the connection is back')
    await page.unroute('**/api/popular_registries*')
    await page.reload()
    await expect(page.locator('.popular-registries')).toBeVisible({ timeout: 10000 })
    await expect(message).toHaveCount(0)
    await demo.show(page.locator('.popular-registries'))
  })
})
