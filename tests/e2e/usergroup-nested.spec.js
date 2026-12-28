const { test, expect } = require('@playwright/test')
const { loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A usergroup's page lists everyone in it, including another usergroup that's a member.
 *
 * Content Editors has e2gods as a member. A visitor opens its page from a link, sees the
 * inner group beside the users, and follows it. A second actor isn't needed. Changes nothing.
 *
 * Watch it: `./tools/e2e-demo.sh usergroup-nested` (E2E_DEMO_DEVICE=mobile for phones).
 */
const CONTENT_EDITORS = 923653

test('a usergroup page lists a usergroup that is a member', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin', '#38495e')

  await demo.scenario('usergroup-nested', [admin], async () => {
    const page = admin.page
    await loginAsE2EAdmin(page)

    await demo.step(page, 'opens the Content Editors usergroup')
    const response = await page.goto(`/node/${CONTENT_EDITORS}`)
    expect(response.status()).toBe(200)

    const main = page.locator('#mainbody')
    const inner = main.getByRole('link', { name: 'e2gods', exact: true }).first()
    const editor = main.getByRole('link', { name: 'e2e_editor', exact: true }).first()
    await expect(editor).toBeVisible({ timeout: 10000 })
    await demo.show(editor)
    await expect(inner).toBeVisible({ timeout: 10000 })
    await demo.show(inner)

    await demo.step(page, 'follows the link to the group inside it')
    await demo.click(inner)
    await expect(page).toHaveTitle(/e2gods/, { timeout: 10000 })
    await expect(page.locator('#mainbody')).toContainText('e2gods')
    await demo.show(page.locator('#mainbody h1, #mainbody h2').first())
  })
})
