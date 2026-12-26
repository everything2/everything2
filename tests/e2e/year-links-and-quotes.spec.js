const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Three pages that did the wrong thing, as a reader and then a member use them:
 *   - Historical Iron Noder Stats: a guest picks a year and gets that year, not the front page (#4580);
 *   - Text Formatter: curly quotes come out as the same kind of straight quote (#2854);
 *   - Create Category: a name made only of characters titles can't have is refused in place,
 *     and what was typed stays (#840).
 *
 * Production gives guests' pages a <base> tag that dev leaves out, and it's what a link of only
 * "?year=2026" goes wrong with, so the guest's pages get one here too.
 *
 * Saves nothing: the category is refused. Watch: `./tools/e2e-demo.sh year-links-and-quotes`.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

test('year links, straight quotes and empty category names', async ({ browser }) => {
  const visitor = await demo.actor(browser, 'guest, then e2e_editor', '#38495e')
  const { page } = visitor

  await demo.scenario('year-links-and-quotes', [visitor], async () => {
    await demo.note(visitor, "Production's base tag", 'Dev leaves it out, so the harness adds it to the pages the guest sees.')
    const isPage = (url) => /Stats/.test(url.pathname)
    await page.route(isPage, async (route) => {
      const response = await route.fetch()
      const body = await response.text()
      await route.fulfill({ response, body: body.replace(/<head[^>]*>/i, (head) => `${head}<base href="${new URL(response.url()).origin}">`) })
    })
    await demo.step(page, 'a guest opens the 2025 Iron Noder stats')
    await page.goto('/title/Historical%20Iron%20Noder%20Stats?year=2025')
    const intro = page.locator('.iron-noder__intro')
    await expect(intro).toContainText('November 2025', { timeout: 10000 })
    await expect(page.locator('base')).toHaveCount(1)
    await expect(page.locator('.iron-noder__year-link--active')).toHaveCSS('color', 'rgb(255, 255, 255)')
    await demo.show(intro)

    await demo.step(page, 'picks another year')
    await demo.click(page.locator('.iron-noder__year-selector').getByText('2026', { exact: true }))
    await expect(page).toHaveURL(/Historical.*Iron.*Noder.*Stats\?year=2026$/, { timeout: 10000 })
    await expect(intro).toContainText('November 2026', { timeout: 10000 })
    await demo.step(page, 'that year opens')
    await demo.show(intro)

    await page.unroute(isPage)

    await demo.step(page, 'signs in and opens the Text Formatter')
    await loginAsE2EEditor(page)
    await page.goto('/title/Text%20Formatter')
    const box = page.locator('.text-formatter__textarea')
    await expect(box).toBeVisible({ timeout: 10000 })
    await box.fill('\u201CDon\u2019t go,\u201D she said.')
    await demo.show(box)
    await demo.step(page, 'formats text that has curly quotes')
    await demo.click(page.locator('.text-formatter__btn--primary'))
    await expect(box).toHaveValue(/"Don't go," she said\./, { timeout: 10000 })
    await demo.step(page, 'double quotes stay double, the apostrophe stays an apostrophe')
    await demo.show(box)

    await page.goto('/title/Create%20Category')
    const name = page.locator('.create-category__text-input')
    await expect(name).toBeVisible({ timeout: 10000 })
    await demo.step(page, 'names a category "[ ]", which leaves nothing once brackets are removed')
    await name.fill('[ ]')
    const html = page.locator('.create-category__html-textarea')
    if (await html.isVisible()) await html.fill('<p>A list.</p>')
    else await page.locator('.create-category .ProseMirror').fill('A list.')
    await demo.click(page.locator('.create-category__submit-button'))
    const error = page.locator('.create-category__error-box[role="alert"]')
    await expect(error).toContainText('title is required', { timeout: 10000 })
    await expect(name).toHaveValue('[ ]')
    await demo.step(page, 'the page says a title is required')
    await demo.show(error)
  })
})
