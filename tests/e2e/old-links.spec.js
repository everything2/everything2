const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')

/**
 * An old link still leads to its page (#4963): links from years ago had their punctuation encoded
 * twice ("%253F" for a question mark). A guest following one lands on the page at its normal
 * address, and the browser tab names the page and the site (#4967).
 *
 * Read-only. Watch: `./tools/e2e-demo.sh old-links`.
 */
test.setTimeout(demo.DEMO ? 120000 : 30000)

test('an old link leads to its page', async ({ browser }) => {
  const visitor = await demo.actor(browser, 'guest', '#38495e')
  const { page } = visitor

  await demo.scenario('old-links', [visitor], async () => {
    await demo.step(page, 'follows an old link: /title/Ask+Everything%253A+Do+I+have+the+Swine+Flu%253F')
    await page.goto('/title/Ask+Everything%253A+Do+I+have+the+Swine+Flu%253F')
    const heading = page.locator('h1').first()
    await expect(heading).toContainText('Ask Everything: Do I have the Swine Flu?', { timeout: 10000 })
    await expect(page).toHaveURL(/\/node\/superdoc\/Ask\+Everything%3A\+Do\+I\+have\+the\+Swine\+Flu%3F$/)
    await expect(page).toHaveTitle('Ask Everything: Do I have the Swine Flu? - Everything2')
    await demo.step(page, `lands on the page. Address: ${new URL(page.url()).pathname}. Tab: "${await page.title()}"`)
    await demo.show(heading, 3000)

    await demo.step(page, 'opens the home page')
    await page.goto('/')
    await expect(page).toHaveTitle('Everything2: A writing website about everything')
    await demo.step(page, `Tab: "${await page.title()}"`)
    await demo.show(page.locator('h1').first(), 2500)
  })
})
