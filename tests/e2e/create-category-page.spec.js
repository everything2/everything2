const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The Create Category page's links read as words and go somewhere real (#4870).
 *
 * A guest opens Create Category and is sent to the login page (#4895). A member opens it: the
 * help links read "Everything2 Help > Everything2 Categories", "category", "usergroup" and
 * "category display page" (not their URLs), and the last one opens Display Categories.
 *
 * Read-only: normaluser11 (pw "blah") only views pages, so it can run beside any other spec.
 */
test.setTimeout(demo.DEMO ? 150000 : 60000)

const MEMBER = 'normaluser11'

test('the Create Category page links read as words', async ({ browser }) => {
  const visitor = await demo.actor(browser, `guest, then ${MEMBER}`, '#38495e')
  const { page } = visitor
  const body = page.locator('.create-category')
  const noUrlText = async () => {
    const texts = await body.locator('a').allTextContents()
    expect(texts.length).toBeGreaterThan(0)
    expect(texts.filter((t) => t.trim().startsWith('/')), 'no link shows a URL').toEqual([])
  }

  await demo.scenario('create-category-page', [visitor], async () => {
    await demo.step(page, 'opens Create Category as a guest')
    await page.goto('/title/Create%20Category')
    // Members only: a guest goes to the login page, which will bring them back (#4895).
    await expect(page).toHaveURL(/\/node\/superdoc\/login\?return=\/title\/Create%2520Category$/, { timeout: 10000 })
    const loginPage = page.locator('.login-page')
    await expect(loginPage).toContainText('Sign in to see that page.', { timeout: 10000 })
    await demo.show(loginPage)

    await demo.step(page, `signs in as ${MEMBER} and opens Create Category`)
    await loginAs(page, MEMBER, 'blah')
    await page.goto('/title/Create%20Category')
    // normaluser11 is below Level 2: the intro shows, with a note in place of the form (#4872).
    await expect(body.locator('.create-category__warning-box')).toBeVisible({ timeout: 10000 })
    await noUrlText()
    const crumb = body.locator('.create-category__breadcrumb')
    await expect(crumb).toHaveText('Everything2 Help > Everything2 Categories')
    await demo.show(crumb)
    for (const name of ['category', 'usergroup', 'category display page']) {
      await expect(body.getByRole('link', { name, exact: true })).toBeVisible()
    }
    await demo.show(body.locator('p').nth(1))

    await demo.step(page, 'follows the "category display page" link')
    await demo.click(body.getByRole('link', { name: 'category display page' }))
    await expect(page).toHaveURL(/\/title\/Display(%20| )Categories$/, { timeout: 10000 })
    await expect(page.locator('h1').first()).toContainText('Display Categories', { timeout: 10000 })
    await demo.show(page.locator('h1').first())
  })
})
