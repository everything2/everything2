const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member opens E2's XML tickers from the Everything Data Pages directory.
 *
 * normaluser20 (pw "blah") opens Everything Data Pages and follows a few ticker links. Each one
 * loads, and the browser's XML parser reads it with its root element and no parser error.
 *
 * No fixtures: the tickers read whatever is in the dev site.
 * Watch: `./tools/e2e-demo.sh xml-tickers`.
 */
const TICKERS = [
  ['New Writeups XML Ticker', 'newwriteups'],
  ['Other Users XML Ticker II', 'otherusers'],
  ['Available Rooms XML Ticker', 'e2rooms'],
  ['Personal Session XML Ticker', 'e2session'],
]

test('a member opens the XML tickers from Everything Data Pages', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser20 (a member)', '#38495e')
  const { page } = member

  await demo.scenario('xml-tickers', [member], async () => {
    await loginAs(page, 'normaluser20', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    for (const [title, root] of TICKERS) {
      await demo.step(page, 'opens Everything Data Pages')
      await page.goto('/title/Everything%20Data%20Pages')
      const link = page.locator('.e2-data-pages__table a', { hasText: title }).first()
      await expect(link, `the directory lists ${title}`).toBeVisible({ timeout: 10000 })
      await demo.show(link)

      await demo.step(page, `opens the ${title}`)
      const loaded = page.waitForEvent('response', (r) => r.request().isNavigationRequest() && r.frame() === page.mainFrame())
      await demo.click(link)
      const body = await (await loaded).text()
      await page.waitForLoadState('load')
      // Read the ticker the way an XML client would: the browser's own XML parser
      const doc = await page.evaluate((xml) => {
        const parsed = new DOMParser().parseFromString(xml, 'application/xml')
        return { root: parsed.documentElement.nodeName, error: parsed.getElementsByTagName('parsererror').length }
      }, body)
      expect(doc.error, `${title} parses as XML`).toBe(0)
      expect(doc.root, `${title} has its root element`).toBe(root)
      await demo.show(page.locator('body'), 1500)
    }

    // The demo's banners can't draw over an XML page, so finish back on the directory
    await demo.step(page, `all ${TICKERS.length} tickers loaded as XML`)
    await page.goto('/title/Everything%20Data%20Pages')
    await demo.show(page.locator('.e2-data-pages__table').last())
  })
})
