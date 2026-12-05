const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member shares a writeup, and the short link brings someone else back to it.
 *
 * normaluser17 (pw "blah") opens a writeup and takes the short link (/s/<code>) from its
 * "Share on Reddit" button. A guest opens that link and lands on the same writeup.
 *
 * No fixtures: the writeup is from the dev seed.
 * Watch: `./tools/e2e-demo.sh share-link` (E2E_DEMO_DEVICE=mobile too).
 */
const E2NODE = 'historical origins of the beverage' // an e2node with a writeup in the dev seed

test('a guest follows a writeup\'s share link back to it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const member = await demo.actor(browser, 'normaluser17 (shares)', '#38495e')
  const guest = await demo.actor(browser, 'a guest (opens the link)', '#2f6f8f')
  const { page } = member

  await demo.scenario('share-link', [member, guest], async () => {
    await loginAs(page, 'normaluser17', 'blah')
    await Promise.all([page.goto('/'), guest.page.goto('/')]) // warm workers, the way readers arrive

    await demo.step(page, `opens "${E2NODE}"`)
    await page.goto(`/title/${encodeURIComponent(E2NODE)}`)
    const share = page.locator('a.writeup-social-link[title="Share on Reddit"]').first()
    await expect(share, 'the writeup has share buttons').toBeAttached({ timeout: 10000 })
    const href = await share.getAttribute('href')
    const shortUrl = new URL(href).searchParams.get('url')
    const shortPath = new URL(shortUrl).pathname
    expect(shortPath, 'the share button carries a short link').toMatch(/^\/s\/[A-Za-z0-9]+$/)
    await demo.show(share)

    await demo.step(guest.page, `opens the shared link ${shortPath}`)
    await guest.page.goto(shortPath)
    await expect(guest.page.locator('h1').first(), 'it lands on the writeup').toContainText(E2NODE, { timeout: 10000 })
    await expect(guest.page.locator('.writeup').first(), 'with the writeup on the page').toBeVisible({ timeout: 10000 })
    await demo.show(guest.page.locator('h1').first())
  })
})
