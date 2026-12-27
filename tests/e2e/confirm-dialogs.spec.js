const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { answerDialog } = require('./fixtures/dialog')

/**
 * The site asks "are you sure?" with its own dialog, and says what went wrong on the page (#4585).
 * It used to use the browser's own boxes, which freeze the page.
 *
 *   - deleting a draft: Cancel keeps it; confirming with a double click deletes it, once;
 *   - leaving a half-edited category: "Keep Editing" keeps the words, "Discard Changes" leaves;
 *   - a bookmark that's refused says why beside the button, and works on the next try.
 *
 * User: a throwaway e2e_tmp_* member who owns the draft and the category (tools/e2e-member.pl).
 * Watch: `./tools/e2e-demo.sh confirm-dialogs` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('the site asks and reports in the page, never in a browser box', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const n = Date.now() % 1e6
  const name = `e2e_tmp_dlg${n}`
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = member
  const browserBoxes = []
  page.on('dialog', (d) => { browserBoxes.push(d.message()); return d.dismiss() })

  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the member and what they made', { result: (o) => o.trim() })
  const post = async (path, data) => (await page.request.post(path, { data })).json()

  await demo.scenario('confirm-dialogs', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name} --level 2`, 'makes a member', { result: () => name })
    await loginAs(page, name, 'blah')
    const { draft } = await post('/api/drafts', { title: `Soup notes ${n}`, doctext: '<p>More salt.</p>' })
    const category = await post('/api/category/create', { title: `Soups ${n}`, doctext: '<p>Every soup worth making.</p>' })
    expect(category.success, JSON.stringify(category)).toBeTruthy()
    await demo.note(member, 'Setup', 'gave them a draft and a category')

    // 1. Deleting a draft
    const deletes = []
    page.on('request', (r) => { if (r.method() === 'DELETE') deletes.push(r.url()) })
    const del = page.getByTitle('Delete this draft')
    await page.goto(`/node/${draft.node_id}`)
    await demo.step(page, 'clicks Delete on a draft')
    await demo.click(del)
    const dialog = page.getByRole('dialog', { name: 'Delete Draft' })
    await expect(dialog).toContainText('Are you sure you want to permanently delete this draft?', { timeout: 10000 })
    await demo.show(dialog)
    await demo.step(page, 'changes their mind: Cancel')
    await answerDialog(page, 'Delete Draft', 'Cancel')
    await expect(del).toBeEnabled()
    expect(deletes).toEqual([])

    await demo.step(page, 'clicks Delete again and, impatient, double-clicks to confirm')
    await demo.click(del)
    await dialog.getByRole('button', { name: 'Delete', exact: true }).dblclick({ timeout: 10000 })
    await expect(page.locator('h1').first()).toHaveText('Drafts', { timeout: 15000 })
    expect(deletes, 'one request, not two').toHaveLength(1)
    await expect(page.locator('body')).not.toContainText(`Soup notes ${n}`)
    await demo.show(page.locator('h1').first())

    // 2. Leaving a half-edited category
    await page.goto(`/node/${category.node_id}?displaytype=edit`)
    const text = page.locator('.category-edit .ProseMirror')
    await expect(text).toContainText('Every soup', { timeout: 15000 })
    await demo.step(page, 'rewrites a category description, then clicks Cancel')
    await text.click()
    await page.keyboard.press('Control+A')
    await page.keyboard.type('Half a thought about')
    const cancel = page.locator('.category-edit__cancel-btn')
    await demo.click(cancel)
    await demo.show(page.getByRole('dialog', { name: 'Unsaved Changes' }))
    await demo.step(page, 'keeps editing: the words are still there')
    await answerDialog(page, 'Unsaved Changes', 'Keep Editing')
    await expect(text).toHaveText('Half a thought about')
    await demo.show(text)
    await demo.step(page, 'clicks Cancel again and discards them')
    await demo.click(cancel)
    await demo.click(page.getByRole('dialog', { name: 'Unsaved Changes' }).getByRole('button', { name: 'Discard Changes' }))
    const description = page.locator('.category-display__description-box')
    await expect(description).toHaveText('Every soup worth making.', { timeout: 15000 })
    await demo.show(description)

    // 3. A refusal is explained beside the button
    await demo.note(member, 'Next request refused', 'the harness answers the next bookmark with an error')
    await page.route(/\/api\/cool\/bookmark\/\d+$/, (route) => route.fulfill({ json: { success: 0, error: 'Please try that again' } }), { times: 1 })
    const bookmark = page.locator('.page-actions button', { hasText: 'Bookmark' })
    await expect(bookmark).toBeEnabled({ timeout: 10000 })
    await demo.step(page, 'bookmarks the category; it is refused, and the page says why')
    await demo.click(bookmark)
    const reason = page.locator('.page-actions').getByRole('alert')
    await expect(reason).toHaveText('Failed to toggle bookmark: Please try that again', { timeout: 10000 })
    await expect(bookmark).toHaveText('Bookmark')
    const { width } = page.viewportSize()
    for (const box of [await reason.boundingBox(), await page.locator('.page-actions button').last().boundingBox()]) {
      expect(box.x + box.width, 'nothing pushed off the side').toBeLessThanOrEqual(width)
    }
    await demo.show(reason)
    await demo.step(page, 'tries again: bookmarked, and the message is gone')
    await demo.click(bookmark)
    await expect(bookmark).toHaveText('Bookmarked', { timeout: 10000 })
    await expect(reason).toHaveCount(0)
    await demo.show(bookmark)

    expect(browserBoxes, 'no browser boxes').toEqual([])
  }, { cleanup })
})
