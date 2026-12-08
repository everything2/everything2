const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A collaborator edits and saves a shared draft, and the author sees it (#4760).
 *
 * The author shares a draft with a collaborator. The collaborator opens it, edits it in the
 * draft page's editor (which leaves out Publish and Delete: those are the author's) and saves.
 * After a reload both of them see the new text, and the author's version history holds the
 * text the collaborator replaced. (The save used to be refused, so nothing a collaborator typed
 * was kept.)
 *
 * Users: normaluser7 is the author, normaluser8 the collaborator (pw "blah"; findable-draft also
 * uses them, on its own drafts). No API sets a draft's collaborators yet (#4773), so the harness
 * puts normaluser8 on the list with updateNode, as the old status form did.
 * Watch: `./tools/e2e-demo.sh draft-collaborator-save`.
 */
test("a collaborator saves an edit to a shared draft and the author sees it", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const author = await demo.actor(browser, 'normaluser7 (author)', '#38495e')
  const collab = await demo.actor(browser, 'normaluser8 (collaborator)', '#2f6f8f')
  const word = `cx${Date.now() % 1e9}${Math.floor(Math.random() * 1e4)}` // digits: soundex ignores them, so the titles always fit
  const title = `Shared notes ${word}`
  const original = `The author's opening paragraph, ${word}.`
  const added = `A paragraph the collaborator added, ${word}.`
  let draftId

  const cleanup = async () => {
    if (draftId) await author.page.request.delete(`/api/drafts/${draftId}`).catch(() => {})
  }

  await demo.scenario('draft-collaborator-save', [author, collab], async () => {
    await Promise.all([loginAs(author.page, 'normaluser7', 'blah'), loginAs(collab.page, 'normaluser8', 'blah')])
    await Promise.all([author.page.goto('/'), collab.page.goto('/')]) // warm workers, the way members arrive

    const created = await (await author.page.request.post('/api/drafts',
      { data: { title, doctext: `<p>${original}</p>` } })).json()
    expect(created.success, 'the author creates the draft').toBeTruthy()
    draftId = created.draft.node_id
    const shared = await (await author.page.request.post(`/api/drafts/${draftId}`, { data: { status: 'shared' } })).json()
    expect(shared.success, 'and shares it').toBeTruthy()
    await demo.note([author, collab], `normaluser7 wrote "${title}" and set it to shared`,
      'Shared: "your chosen collaborators can also edit". Done through the drafts API.')
    await demo.shell([author, collab],
      `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e '` +
      `initEverything("everything"); my $d = $DB->getNodeById(${draftId}, "force"); ` +
      `$d->{collaborators} = "normaluser8"; print $DB->updateNode($d, -1) ? "collaborators: $d->{collaborators}" : "failed"'`,
      'lists normaluser8 as a collaborator (no API for this yet, #4773)',
      { result: (out) => out.trim() })

    await demo.step(collab.page, "opens normaluser7's shared draft")
    await collab.page.goto(`/node/${draftId}`)
    const collaborators = collab.page.locator('.draft-page__meta-info', { hasText: 'Collaborators:' })
    await expect(collaborators, 'the draft lists them as a collaborator').toContainText('normaluser8', { timeout: 15000 })
    const toolbar = collab.page.locator('.draft-page__toolbar')
    await expect(toolbar.locator('.e2-action-chip', { hasText: 'Edit' }), 'they are offered Edit').toBeVisible()
    await expect(toolbar.locator('.e2-action-chip', { hasText: /Publish|Delete/ }), 'but not Publish or Delete').toHaveCount(0)
    await demo.show(toolbar)

    await demo.step(collab.page, 'clicks Edit')
    await demo.click(toolbar.locator('.e2-action-chip', { hasText: 'Edit' }))
    const footer = collab.page.locator('.inline-editor-footer')

    await demo.step(collab.page, 'adds a paragraph')
    const body = collab.page.locator('.inline-editor .ProseMirror')
    await body.waitFor({ timeout: 10000 })
    await body.click()
    await collab.page.keyboard.press('Control+End')
    await collab.page.keyboard.press('Enter')
    await collab.page.keyboard.type(added)

    await demo.step(collab.page, 'clicks Save')
    await demo.click(footer.getByRole('button', { name: 'Save' }))
    await expect(collab.page.locator('.inline-editor-status'), 'the save goes through')
      .toContainText('All changes saved', { timeout: 15000 })
    await demo.show(collab.page.locator('.inline-editor-status'))
    await expect(collab.page.locator('.inline-editor-title')).toHaveText("Editing normaluser7's draft")
    await expect(footer, 'the editor says only the author publishes').toContainText('Only normaluser7 can publish it')
    await expect(footer.getByRole('button', { name: /Publish|Delete Draft/ }), 'and offers no Publish or Delete')
      .toHaveCount(0)
    await demo.show(footer)

    await demo.step(collab.page, 'reloads the draft')
    await collab.page.reload()
    const collabView = collab.page.locator('.draft-page')
    await expect(collabView, 'their paragraph is still there').toContainText(added, { timeout: 15000 })
    await demo.show(collabView.getByText(added))

    await demo.step(author.page, 'opens the draft')
    await author.page.goto(`/node/${draftId}`)
    const authorView = author.page.locator('.draft-page')
    await expect(authorView, "the author sees the collaborator's paragraph").toContainText(added, { timeout: 15000 })
    await expect(authorView).toContainText(original)
    await demo.show(authorView.getByText(added))

    await demo.step(author.page, 'opens Version History for the draft on their Drafts page')
    await author.page.goto('/title/Drafts')
    const showDrafts = author.page.getByRole('button', { name: /Show Drafts/ }) // the list is folded away on phones
    if (await showDrafts.isVisible({ timeout: 5000 }).catch(() => false)) await demo.click(showDrafts)
    await demo.click(author.page.locator('.editor-beta-draft-title', { hasText: title }))
    await demo.click(author.page.getByRole('button', { name: 'Version History' }))
    await demo.click(author.page.locator('.editor-beta-version-item').first())
    const preview = author.page.locator('.editor-beta-version-preview-content')
    await expect(preview, 'their history keeps the text from before the edit').toContainText(original, { timeout: 10000 })
    await expect(preview).not.toContainText(added)
    await demo.show(preview)
  }, { cleanup })
})
