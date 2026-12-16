const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The Create Category page's links read as words and go somewhere real (#4870).
 *
 * A guest opens Create Category: it asks them to log in, and the "logged in" link opens the login
 * page. A member opens it: the help links read "Everything2 Help > Everything2 Categories",
 * "category", "usergroup" and "category display page" (not their URLs), and the last one opens
 * Display Categories.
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
    await expect(body).toContainText('You must be logged in to create a category.', { timeout: 10000 })
    await noUrlText()
    const login = body.getByRole('link', { name: 'logged in' })
    await demo.show(body)

    await demo.step(page, 'follows the "logged in" link')
    await demo.click(login)
    await expect(page).toHaveURL(/\/title\/login$/, { timeout: 10000 })
    await expect(page.locator('#mainbody')).toContainText(/password/i, { timeout: 10000 })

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
