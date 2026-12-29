const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A search finds an e2node by the words of the title it has now (#5084), not the one it was made with.
 *
 * An editor renames one on Quick Rename and searches for a word of each title.
 * Watch it: `./tools/e2e-demo.sh retitled-node-search`
 */
const pick = (from) => from[Math.floor(Math.random() * from.length)]
const word = () => Array.from({ length: 6 }, () => pick('bdgklmrt') + pick('aou')).join('')

test('a renamed e2node is found by its new title', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const [was, is] = [word(), word()]
  const oldTitle = `The city of ${was}`
  const newTitle = `The city of ${is}`
  const editor = await demo.actor(browser, 'e2e_editor (renaming)', '#38495e')
  const { page } = editor
  const adminCtx = await browser.newContext()
  const admin = await adminCtx.newPage()
  let id

  const cleanup = async () => {
    if (id) await admin.request.post(`/api/nodes/${id}/action/delete`).catch(() => {})
    await adminCtx.close()
  }

  await demo.scenario('retitled-node-search', [editor], async () => {
    await Promise.all([loginAsE2EEditor(page), loginAsE2EAdmin(admin)])
    const made = await (await admin.request.post('/api/node/create', { data: { type: 'e2node', title: oldTitle } })).json()
    id = made.node_id
    expect(id, 'the e2node is made').toBeTruthy()
    await demo.note(editor, `There is an e2node called "${oldTitle}"`, 'made in a session that is not recorded')

    await page.goto('/title/Quick%20Rename')
    await demo.step(page, `renames it to "${newTitle}"`)
    const fields = page.locator('.quick-rename input[type="text"]')
    await fields.nth(0).fill(oldTitle, { timeout: 15000 })
    await fields.nth(1).fill(newTitle)
    await demo.click(page.locator('.quick-rename button[type="submit"]'))
    const renamed = page.getByText('Renamed and repaired')
    await expect(renamed).toBeVisible({ timeout: 15000 })
    await demo.show(renamed)

    await demo.step(page, `searches for "${is}"`)
    await page.goto(`/?node=${is}&match_all=1`)
    const found = page.locator('.findings-item a', { hasText: newTitle })
    await expect(found).toBeVisible({ timeout: 15000 })
    await demo.show(found)

    await demo.step(page, `searches for "${was}", which it isn't called any more`)
    await page.goto(`/?node=${was}&match_all=1`)
    const none = page.locator('.findings-header')
    await expect(none).toContainText("couldn't find anything", { timeout: 15000 })
    await demo.show(none)
  }, { cleanup })
})
