const { test, expect } = require('@playwright/test')
const { loginAs, loginAsRoot, loginAsE2EEditor } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Links that carry a page's parameters still open what they name (#4789), now that React reads
 * them (react/utils/urlParams.js): Display Categories, The Oracle, Message Inbox and Drafts.
 *
 * Users: normaluser11 writes a findable and a private draft and messages normaluser12, who reads
 * both (no other spec signs in as either); e2e_editor and root only look. Everything made is
 * removed at the end.
 * Watch: `./tools/e2e-demo.sh url-params` (E2E_DEMO_DEVICE=mobile too).
 */
test.describe('links with parameters', () => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const wait = { timeout: 15000 }

  test('a visitor follows a Display Categories link', async ({ page }) => {
    const sorted = page.waitForRequest((r) => r.url().includes('/api/display_categories'))
    await page.goto('/title/Display%20Categories?o=m&m=root')
    expect(new URL((await sorted).url()).search).toBe('?p=0&m=root&o=m')
    await expect(page.locator('.display-categories__input')).toHaveValue('root', wait)
    await expect(page.locator('.display-categories__select')).toHaveValue('m')

    await page.locator('.display-categories__input').fill('')
    await page.getByRole('button', { name: 'Submit' }).click()
    await expect(page).toHaveURL(/\/title\/Display%20Categories\?o=m$/)
    await expect(page.locator('.display-categories__td a').first()).toBeVisible(wait)
  })

  test('staff look a member up in The Oracle', async ({ browser }) => {
    const admin = await demo.actor(browser, 'root (admin)', '#38495e')
    const editor = await demo.actor(browser, 'e2e_editor (editor)', '#2f6f8f')

    await demo.scenario('url-params-oracle', [admin, editor], async () => {
      await Promise.all([loginAsRoot(admin.page), loginAsE2EEditor(editor.page)])
      const table = (actor) => actor.page.locator('.oracle__table')

      await demo.step(admin.page, 'looks normaluser1 up')
      await admin.page.goto('/title/The%20Oracle')
      await admin.page.locator('input[name="the_oracle_subject"]').fill('normaluser1')
      await demo.click(admin.page.getByRole('button', { name: 'Look Up' }))
      await expect(admin.page).toHaveURL(/the_oracle_subject=normaluser1/)
      await expect(table(admin)).toBeVisible(wait)
      await demo.show(table(admin).locator('tr').first())

      await demo.step(admin.page, 'opens one setting to edit')
      const edit = table(admin).locator('a[href*="varEdit="]').first()
      await demo.click(edit)
      await expect(admin.page.getByText('Editing normaluser1')).toBeVisible(wait)
      await demo.show(admin.page.getByRole('button', { name: 'Save' }))

      await demo.step(editor.page, 'follows the same link: the short list, and nothing to edit')
      await editor.page.goto('/title/The%20Oracle?the_oracle_subject=normaluser1&userEdit=normaluser1&varEdit=nodelets')
      await expect(editor.page.getByText('abbreviated list of user settings')).toBeVisible(wait)
      await expect(editor.page.getByRole('heading', { name: /Variables for normaluser1/ })).toBeVisible(wait)
      const names = await editor.page.locator('.oracle__table tr td:first-child').allTextContents()
      expect(names.filter((name) => !['browser', 'easter_eggs', 'nodelets', 'userstyle', 'wuhead'].includes(name.trim()))).toEqual([])
      await expect(editor.page.locator('.oracle__table a[href*="varEdit="]')).toHaveCount(0)
      await demo.show(editor.page.getByRole('heading', { name: /Variables for normaluser1/ }))
    })
  })

  test("a member opens another's messages and drafts from links", async ({ browser }) => {
    const reader = await demo.actor(browser, 'normaluser12 (reader)', '#38495e')
    const { page } = reader
    const stamp = Date.now()
    const authorCtx = await browser.newContext()
    const author = await authorCtx.newPage()
    const drafts = []

    const cleanup = async () => {
      for (const id of drafts) await author.request.delete(`/api/drafts/${id}`).catch(() => {})
      const mine = await (await page.request.get('/api/messages/?limit=100')).json().catch(() => [])
      for (const m of [].concat(mine).filter((m) => (m.msgtext || '').includes(stamp))) {
        await page.request.post(`/api/messages/${m.message_id}/action/delete`).catch(() => {})
      }
      await authorCtx.close().catch(() => {})
    }

    await demo.scenario('url-params-member', [reader], async () => {
      await loginAs(author, 'normaluser11', 'blah')
      await loginAs(page, 'normaluser12', 'blah')
      for (const status of ['findable', 'private']) {
        const made = await (await author.request.post('/api/drafts', { data: { title: `${status} ${stamp}`, doctext: '<p>text</p>' } })).json()
        drafts.push(made.draft.node_id)
        await author.request.post(`/api/drafts/${made.draft.node_id}`, { data: { status } })
      }
      await author.request.post('/api/messages/create', { data: { for: 'normaluser12', message: `hello ${stamp}` } })
      await page.request.post('/api/messages/create', { data: { for: 'normaluser12', message: `note to self ${stamp}` } })
      await demo.note(reader, 'normaluser11 sent a message and saved two drafts', 'One findable, one private; done through the API.')

      await demo.step(page, 'opens their inbox: everyone\'s messages')
      await page.goto('/title/Message%20Inbox')
      const inbox = page.locator('.message-inbox')
      await expect(inbox.getByText(`hello ${stamp}`)).toBeVisible(wait)
      await expect(inbox.getByText(`note to self ${stamp}`)).toBeVisible(wait)

      await demo.step(page, 'follows a "/msgs from me" link: only that sender\'s')
      await page.goto('/title/Message%20Inbox?fromuser=normaluser11')
      await expect(inbox.getByText(`hello ${stamp}`)).toBeVisible(wait)
      await expect(inbox.getByText(`note to self ${stamp}`)).toHaveCount(0)
      await demo.show(inbox.getByText(`hello ${stamp}`))

      await demo.step(page, "opens normaluser11's drafts: the findable one, read-only")
      await page.goto('/title/Drafts?other_user=normaluser11')
      await expect(page.getByText(`findable ${stamp}`)).toBeVisible(wait)
      await expect(page.locator('.editor-beta-readonly-notice')).toContainText("normaluser11's findable drafts")
      await expect(page.getByText(`private ${stamp}`)).toHaveCount(0)
      await demo.show(page.getByText(`findable ${stamp}`))
    }, { cleanup })
  })
})
