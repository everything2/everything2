const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * The Add to Page modal loads its usergroups without first claiming there are none (#4690).
 *
 * The modal used to paint "No usergroups available" for a moment before the list arrived,
 * which a member in several usergroups could see flash by. A MutationObserver installed
 * before the click records every text the modal shows from its first frame, so the check
 * covers frames too quick to see. Nothing is posted.
 *
 * User: genericdev (pw "blah", a clientdev member who can post to its weblog).
 * Watch: `./tools/e2e-demo.sh add-to-page-modal` (E2E_DEMO_DEVICE=mobile for phones).
 */
const PAGE = '/title/historical%20origins%20of%20the%20beverage' // an e2node in the dev seed

test('the Add to Page modal shows Loading, then the usergroups', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 120000 : 45000)
  const member = await demo.actor(browser, 'genericdev (member)', '#38495e')

  await demo.scenario('add-to-page-modal', [member], async () => {
    await loginAs(member.page, 'genericdev', 'blah')
    await member.page.goto('/') // warm workers, the way members arrive

    await demo.step(member.page, 'opens a page')
    await member.page.goto(PAGE)
    const button = member.page.getByRole('button', { name: /Add to Page/ }).first()
    await expect(button, 'the page offers Add to Page').toBeVisible({ timeout: 15000 })

    // Record every text the modal shows, from the moment it is added
    await member.page.evaluate(() => {
      window.__modalTexts = []
      new MutationObserver(() => {
        const modal = document.querySelector('.modal-compact__content')
        if (modal) window.__modalTexts.push(modal.textContent)
      }).observe(document.body, { childList: true, subtree: true, characterData: true })
    })

    await demo.step(member.page, 'clicks Add to Page')
    await demo.click(button)
    const select = member.page.locator('.modal-compact select.modal-compact__select')
    await expect(select, 'the usergroup list loads').toBeVisible({ timeout: 10000 })
    await expect(select.locator('option', { hasText: 'clientdev' }), 'with their usergroup in it').toHaveCount(1)
    await demo.show(member.page.locator('.modal-compact'))

    const seen = await member.page.evaluate(() => window.__modalTexts)
    expect(seen.length, 'the observer saw the modal').toBeGreaterThan(0)
    expect(seen.filter(t => /No usergroups available/.test(t)),
      'the modal never said there were no usergroups').toEqual([])
  })
})
