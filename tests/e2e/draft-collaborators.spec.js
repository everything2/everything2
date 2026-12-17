const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * The author names a collaborator in the Drafts editor, and that collaborator can then edit (#4773).
 *
 * A draft's collaborators decide who may edit it, but nothing let the author set them. The
 * Drafts editor now has a Collaborators field under a saved draft. Before the author adds
 * them, the collaborator can't open the draft. The author types a name with a typo, and the
 * save is refused with the unknown name shown (nothing is saved). They fix it, and the site
 * stores the name as it spells it. After that the collaborator opens the draft, edits and
 * saves, and the author sees the edit.
 *
 * Users: normaluser7 is the author (pw "blah"; other draft specs also use them, on their own
 * drafts). normaluser9 is the collaborator (pw "blah"); the other specs using them leave drafts alone.
 * Watch: `./tools/e2e-demo.sh draft-collaborators`.
 */
test('the author adds a collaborator to a draft, who can then edit it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const author = await demo.actor(browser, 'normaluser7 (author)', '#38495e')
  const collab = await demo.actor(browser, 'normaluser9 (collaborator)', '#2f6f8f')
  const word = `cl${Date.now() % 1e9}${Math.floor(Math.random() * 1e4)}`
  const title = `Notes to share ${word}`
  const original = `The author's opening paragraph, ${word}.`
  const added = `A paragraph the collaborator added, ${word}.`
  const typo = `normaluserr9x${word}`
  let draftId

  const cleanup = async () => {
    if (draftId) await author.page.request.delete(`/api/drafts/${draftId}`).catch(() => {})
  }

  await demo.scenario('draft-collaborators', [author, collab], async () => {
    await Promise.all([loginAs(author.page, 'normaluser7', 'blah'), loginAs(collab.page, 'normaluser9', 'blah')])
    await Promise.all([author.page.goto('/'), collab.page.goto('/')]) // warm workers, the way members arrive

    const created = await (await author.page.request.post('/api/drafts',
      { data: { title, doctext: `<p>${original}</p>` } })).json()
    expect(created.success, 'the author creates the draft').toBeTruthy()
    draftId = created.draft.node_id
    await demo.note([author, collab], `normaluser7 wrote "${title}"`,
      'A new draft is private and has no collaborators. Made through the drafts API.')

    await demo.step(collab.page, "tries to open normaluser7's draft")
    await collab.page.goto(`/node/${draftId}`)
    await expect(collab.page.locator('h1').first(), 'the page loads').toBeVisible({ timeout: 15000 })
    await expect(collab.page.locator('body'), "but they can't see the draft").not.toContainText(original)
    await expect(collab.page.locator('.draft-page__toolbar .e2-action-chip', { hasText: 'Edit' })).toHaveCount(0)
    await demo.show(collab.page.locator('h1').first())

    await demo.step(author.page, 'opens the draft on their Drafts page')
    await author.page.goto('/title/Drafts')
    if ((author.page.viewportSize()?.width ?? 1280) < 768) { // the list is folded away on phones
      await demo.click(author.page.getByRole('button', { name: /Show Drafts/ }))
    }
    await demo.click(author.page.locator('.editor-beta-draft-title', { hasText: title }))
    const field = author.page.getByLabel('Collaborators')
    await expect(field, 'a saved draft has a Collaborators field').toHaveValue('', { timeout: 10000 })
    await demo.show(author.page.locator('.editor-beta-collaborators'))

    await demo.step(author.page, `sets the status to shared and types "normaluser9, ${typo}"`)
    await author.page.locator('.editor-beta-status-select').selectOption('shared')
    await field.fill(`normaluser9, ${typo}`)
    await demo.step(author.page, 'clicks Save')
    await demo.click(author.page.getByRole('button', { name: 'Save', exact: true }))
    const problem = author.page.locator('.editor-beta-save-error')
    await expect(problem, 'the save is refused, naming the unknown name').toContainText(`No user or usergroup called "${typo}"`, { timeout: 10000 })
    await expect(field, 'what they typed stays, to fix').toHaveValue(`normaluser9, ${typo}`)
    await demo.show(problem)
    const unsaved = await (await author.page.request.get(`/api/drafts/${draftId}`)).json()
    expect(unsaved.draft.collaborators, 'nothing was saved').toBe('')
    expect(unsaved.draft.status, 'not even the status').toBe('private')

    await demo.step(author.page, 'fixes it to "NormalUser9" and saves')
    await field.fill('NormalUser9')
    await demo.click(author.page.getByRole('button', { name: 'Save', exact: true }))
    await expect(author.page.locator('.editor-beta-save-status--saved'), 'this save goes through').toContainText('Saved at', { timeout: 10000 })
    await expect(field, 'the name is stored as the site spells it').toHaveValue('normaluser9')
    await demo.show(author.page.locator('.editor-beta-collaborators'))

    await demo.step(collab.page, 'reloads the draft')
    await collab.page.reload()
    const collaborators = collab.page.locator('.draft-page__meta-info', { hasText: 'Collaborators:' })
    await expect(collaborators, 'the draft now lists them').toContainText('normaluser9', { timeout: 15000 })
    await expect(collab.page.locator('.draft-page'), 'and they can read it').toContainText(original)
    const toolbar = collab.page.locator('.draft-page__toolbar')
    await expect(toolbar.locator('.e2-action-chip', { hasText: 'Edit' }), 'and are offered Edit').toBeVisible()
    await demo.show(toolbar)

    await demo.step(collab.page, 'clicks Edit and adds a paragraph')
    await demo.click(toolbar.locator('.e2-action-chip', { hasText: 'Edit' }))
    const body = collab.page.locator('.inline-editor .ProseMirror')
    await body.waitFor({ timeout: 10000 })
    await body.locator('p').last().click() // into the last paragraph, then to its end
    await collab.page.keyboard.press('End')
    await collab.page.keyboard.press('Enter')
    await collab.page.keyboard.type(added)
    await demo.step(collab.page, 'clicks Save')
    await demo.click(collab.page.locator('.inline-editor-footer').getByRole('button', { name: 'Save' }))
    await expect(collab.page.locator('.inline-editor-status'), 'their save goes through')
      .toContainText('All changes saved', { timeout: 15000 })
    await demo.show(collab.page.locator('.inline-editor-status'))

    await demo.step(author.page, 'opens the draft')
    await author.page.goto(`/node/${draftId}`)
    const authorView = author.page.locator('.draft-page')
    await expect(authorView, "the author sees the collaborator's paragraph").toContainText(added, { timeout: 15000 })
    await demo.show(authorView.getByText(added))
  }, { cleanup })
})
