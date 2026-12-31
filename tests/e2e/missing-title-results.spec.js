const { test, expect } = require('@playwright/test')
const { loginAsE2EUser } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A title that isn't there, as a guest gets it from a link: the page comes at once and then looks for the title.
 * Searching with the form, and being signed in, still give a page with the results on it.
 *
 * Watch it: `./tools/e2e-demo.sh missing-title-results`
 */
const nonsense = () => `zq${Math.random().toString(36).slice(2, 10)}`

test('a link to a title that is not there still shows what is like it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const guest = await demo.actor(browser, 'a guest', '#38495e')
  const { page } = guest
  const memberCtx = await browser.newContext()
  const member = await memberCtx.newPage()
  const asked = []
  page.on('request', (r) => { if (/\/api\/pagestate/.test(r.url())) asked.push(r.url()) })
  const header = page.locator('.findings-header')
  const found = page.locator('.findings-item a', { hasText: /^tomato$/i })

  await demo.scenario('missing-title-results', [guest], async () => {
    await demo.step(page, 'follows a link to "tomato", with a word too many')
    await page.goto('/title/tomato+ketchupy')
    await expect(found.first()).toBeVisible({ timeout: 15000 })
    await expect(header).toContainText("Here's the stuff we found")
    expect(asked, 'the page asked for the results once').toHaveLength(1)
    await demo.show(found.first())

    await demo.step(page, 'follows one to a title nothing is like')
    const word = nonsense()
    await page.goto(`/title/${word}`)
    await expect(header).toHaveText(`We couldn't find anything for "${word}".`, { timeout: 15000 })
    await demo.show(header)

    await demo.step(page, 'searches for "tomato" from there')
    asked.length = 0
    const box = page.locator('.findings-form .findings-text-input')
    await box.fill('tomato soup')
    await demo.show(box)
    await demo.click(page.locator('.findings-form button[name="searchy"]'))
    await expect(found.first()).toBeVisible({ timeout: 15000 })
    expect(asked, 'the results came with the page').toHaveLength(0)
    await demo.show(found.first())

    await demo.step(page, 'follows a link when the results cannot be had')
    await page.route('**/api/pagestate*', (route) => route.abort())
    await page.goto('/title/tomato+ketchupy')
    await expect(header).toContainText("We couldn't look for", { timeout: 15000 })
    await expect(page.locator('.findings-form')).toBeVisible()
    await demo.show(header)

    await loginAsE2EUser(member)
    await member.goto('/title/tomato+ketchupy')
    await expect(member.locator('.findings-item a', { hasText: /^tomato$/i }).first()).toBeVisible({ timeout: 15000 })
  }, { cleanup: () => memberCtx.close() })
})
