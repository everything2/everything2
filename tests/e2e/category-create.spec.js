const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Create Category, as a member uses it:
 *   - fill in a name and description and press "Create It!": the new category's page opens;
 *   - when the server won't make one, the page says why, in place, and keeps what they typed.
 *     Here the member's session has ended (signed out elsewhere) by the time they submit, so
 *     the page should say they must be logged in, not "Error creating category" (#4663).
 *
 * e2e_editor makes the category (below Level 2, only content editors may); e2e_admin,
 * unrecorded, deletes it afterwards. Watch: `./tools/e2e-demo.sh category-create`.
 */
test('a member creates a category, and sees why when one is refused', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const user = await demo.actor(browser, 'e2e_editor (member)', '#38495e')
  const { page } = user
  const adminCtx = await browser.newContext()
  const admin = await adminCtx.newPage()
  const stamp = Date.now().toString(36)
  const title = `Books worth rereading ${stamp}`
  let cat

  const cleanup = async () => {
    if (!cat) {
      const n = await (await admin.request.get(`/api/nodes/lookup/category/${encodeURIComponent(title)}`)).json().catch(() => null)
      cat = n && n.node_id
    }
    if (cat) await admin.request.post(`/api/nodes/${cat}/action/delete`).catch(() => {})
    await adminCtx.close()
  }

  // The description is rich text or raw HTML, depending on the user's saved preference.
  const describe = async (text) => {
    const html = page.locator('.create-category__html-textarea')
    if (await html.isVisible()) {
      await html.fill(`<p>${text}</p>`)
    } else {
      const rich = page.locator('.create-category .ProseMirror')
      await rich.click()
      await rich.fill(text)
      await expect(rich).toHaveText(text)
    }
  }

  await demo.scenario('category-create', [user], async () => {
    await Promise.all([loginAsE2EEditor(page), loginAsE2EAdmin(admin)])

    // 1. Create one.
    await page.goto('/title/Create%20Category')
    const name = page.locator('.create-category__text-input')
    await expect(name).toBeVisible({ timeout: 10000 })
    await demo.step(page, 'names a new category and describes it')
    await name.fill(title)
    await describe('Novels I keep coming back to.')
    await demo.step(page, 'presses "Create It!"')
    await demo.click(page.locator('.create-category__submit-button'))
    await expect(page.locator('h1.page-header__title')).toHaveText(title, { timeout: 10000 })
    cat = await page.evaluate(() => window.e2 && window.e2.node_id)
    await demo.step(page, 'the new category opens')
    await demo.show(page.locator('h1.page-header__title'))

    // 2. A refusal: the session ends before they submit the next one.
    const second = `Plays worth rereading ${stamp}`
    await page.goto('/title/Create%20Category')
    await expect(name).toBeVisible({ timeout: 10000 })
    await demo.step(page, 'starts another category')
    await name.fill(second)
    await describe('Scripts I keep coming back to.')
    await demo.note(user, 'The member is signed out', 'Their session ends (signed out in another tab) before they submit.')
    await page.context().clearCookies()
    await demo.step(page, 'presses "Create It!"')
    const res = page.waitForResponse((r) => r.url().includes('/api/category/create'))
    await demo.click(page.locator('.create-category__submit-button'))
    const answer = await res
    expect(answer.status(), 'refusals are HTTP 200').toBe(200)
    expect((await answer.json()).success).toBeFalsy()

    const error = page.locator('.create-category__error-box[role="alert"]')
    await expect(error).toHaveText('Must be logged in', { timeout: 10000 })
    await demo.step(page, 'the page says why, and keeps what they typed')
    await demo.show(error)
    await expect(name).toHaveValue(second)
    await expect(page.locator('.create-category__submit-button')).toBeEnabled()
    expect(page.url()).toContain('Create%20Category')
  }, { cleanup })
})
