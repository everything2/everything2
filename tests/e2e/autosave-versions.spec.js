const { test, expect } = require('@playwright/test')
const { loginAsE2EUser } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * The Drafts page saves what a writer types once a minute, and Version History brings back an
 * earlier text. After either, every load of the draft shows the same text, whichever worker
 * serves it. The draft is viewed many times first, so every worker has it cached before the save.
 *
 * The browser's clock is moved on a minute instead of waiting for it. e2e_user owns the draft
 * (created through the API as setup) and deletes it afterwards.
 * Watch: `./tools/e2e-demo.sh autosave-versions`.
 */
const LOADS = 40

test('an autosave and a restored version show on every load', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const writer = await demo.actor(browser, 'e2e_user (writer)', '#38495e')
  const { page } = writer
  const stamp = `${Date.now() % 1e9}${Math.floor(Math.random() * 1e4)}`
  const title = `Autosaving drafts ${stamp}`
  const first = `First thoughts ${stamp}`
  const second = `Second thoughts ${stamp}`
  let draftId

  const cleanup = async () => {
    if (draftId) await page.request.delete(`/api/drafts/${draftId}`).catch(() => {})
  }

  // Of `LOADS` page loads (spread over the workers), how many show each text
  const loadMany = async () => {
    const counts = { first: 0, second: 0 }
    for (let i = 0; i < LOADS; i++) {
      const html = await (await page.request.get(`/node/${draftId}`)).text()
      if (html.includes(first)) counts.first++
      if (html.includes(second)) counts.second++
    }
    return counts
  }

  await demo.scenario('autosave-versions', [writer], async () => {
    await loginAsE2EUser(page)

    const created = await (await page.request.post('/api/drafts', {
      data: { title, doctext: `<p>${first}</p>` },
    })).json()
    expect(created.success).toBeTruthy()
    draftId = created.draft.node_id
    expect(await loadMany(), 'every load shows the first text').toEqual({ first: LOADS, second: 0 })
    await demo.note(writer, 'Setup', `a new draft, loaded ${LOADS} times so every worker has it cached`)

    await demo.step(page, 'opens the draft on the Drafts page and rewrites it')
    await page.clock.install()
    await page.goto('/title/Drafts')
    const showDrafts = page.getByRole('button', { name: /Show Drafts/ }) // the list is folded away on phones
    if (await showDrafts.isVisible({ timeout: 5000 }).catch(() => false)) await demo.click(showDrafts)
    await demo.click(page.locator('.editor-beta-draft-title', { hasText: title }))
    const mode = page.locator('.editor-beta-main .e2-mode-toggle')
    await expect(mode).toBeVisible({ timeout: 10000 })
    if (await mode.locator('.active').textContent() === 'HTML') await mode.click() // as another spec may have left it
    const editor = page.locator('.editor-beta-main .ProseMirror')
    await expect(editor).toContainText(first, { timeout: 10000 })
    await editor.fill(second)

    await demo.step(page, 'waits a minute: the text is saved')
    const autosaved = page.waitForResponse((r) => new URL(r.url()).pathname === '/api/autosave', { timeout: 15000 })
    await page.clock.runFor(61000)
    expect((await (await autosaved).json()).saved, 'the autosave stored the text').toBe(1)
    await expect(page.locator('.editor-beta-save-status--saved')).toBeVisible({ timeout: 10000 })
    await demo.show(page.locator('.editor-beta-save-status'))

    const afterSave = await loadMany()
    await demo.note(writer, 'Reloads', `${afterSave.second} of ${LOADS} loads show the new text`)
    expect(afterSave, 'every load shows the autosaved text').toEqual({ first: 0, second: LOADS })

    await demo.step(page, 'restores the first text from Version History')
    await demo.click(page.getByRole('button', { name: 'Version History' }))
    await demo.click(page.locator('.editor-beta-version-item').first())
    await expect(page.locator('.editor-beta-version-preview-content')).toContainText(first, { timeout: 10000 })
    await demo.click(page.getByRole('button', { name: 'Restore This Version' }))
    await expect(editor, 'the editor has the first text again').toContainText(first, { timeout: 10000 })
    await expect(editor).not.toContainText(second)
    await demo.show(editor)

    const afterRestore = await loadMany()
    await demo.note(writer, 'Reloads', `${afterRestore.first} of ${LOADS} loads show the restored text`)
    expect(afterRestore, 'every load shows the restored text').toEqual({ first: LOADS, second: 0 })
  }, { cleanup })
})
