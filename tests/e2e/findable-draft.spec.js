const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A findable draft can be read by any logged-in user (#4641).
 *
 * "Findable" is described as "Visible to all logged-in users": another member finds it in search
 * results and can open and read it, but only the author edits it. Guests see nothing.
 *
 * Users: normaluser7 writes the draft (setup through the API, in a context that isn't
 * recorded), normaluser8 finds and reads it (pw "blah"; no other spec signs in as either).
 * Controls: the author sees an Edit button on the same page (so its absence for the reader
 * means something), and a guest opening the draft's address gets none of its text.
 * Watch: `./tools/e2e-demo.sh findable-draft` (E2E_DEMO_DEVICE=mobile too).
 */
test('another member finds a findable draft in search and reads it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const reader = await demo.actor(browser, 'normaluser8 (another member)', '#38495e')
  const { page } = reader
  const word = `fx${Date.now() % 1e9}${Math.floor(Math.random() * 1e4)}` // digits: soundex ignores them, so the titles always fit
  const title = `Findable notes ${word}`
  const text = `Notes anyone signed in may read, ${word}.`

  const authorCtx = await browser.newContext()
  const author = await authorCtx.newPage()
  const guestCtx = await browser.newContext()
  const guest = await guestCtx.newPage()
  let draftId

  const cleanup = async () => {
    if (draftId) await author.request.delete(`/api/drafts/${draftId}`).catch(() => {})
    await authorCtx.close().catch(() => {})
    await guestCtx.close().catch(() => {})
  }

  await demo.scenario('findable-draft', [reader], async () => {
    await loginAs(author, 'normaluser7', 'blah')
    const created = await (await author.request.post('/api/drafts', { data: { title, doctext: `<p>${text}</p>` } })).json()
    expect(created.success).toBeTruthy()
    draftId = created.draft.node_id
    const status = await (await author.request.post(`/api/drafts/${draftId}`, { data: { status: 'findable' } })).json()
    expect(status.success).toBeTruthy()
    await demo.note(reader, `normaluser7 saved "${title}" as findable`,
      'Findable: "Visible to all logged-in users". Done through the drafts API, in a session that is not recorded.')

    // The author's own view of the page has an Edit button: the reader's must not.
    await author.goto(`/node/${draftId}`)
    await expect(author.locator('.draft-page__toolbar .e2-action-chip', { hasText: 'Edit' })).toBeVisible({ timeout: 10000 })

    await loginAs(page, 'normaluser8', 'blah')
    await page.goto('/') // a warm worker, the way a member arrives

    await demo.step(page, `searches for "${word}"`)
    const search = page.locator('#searchform input[type="text"], #searchform input[type="search"]').first()
    await search.click()
    await search.fill(word)
    await search.press('Enter')
    const result = page.locator('a', { hasText: title }).first()
    await expect(result, 'the draft is in the search results').toBeVisible({ timeout: 15000 })
    await demo.show(result)

    await demo.step(page, 'opens it')
    await demo.click(result)
    const body = page.locator('.draft-page')
    await expect(body, 'the draft opens and its text shows').toContainText(text, { timeout: 15000 })
    await demo.show(page.locator('.draft-page').getByText(text).first())
    const notice = page.locator('.writeup-draft-notice')
    await expect(notice, 'the page says who can read it').toContainText('Any logged-in user can find and read it')
    await demo.show(notice)
    await demo.step(page, 'they can read it, but there is no Edit button: only the author edits it')
    await expect(page.locator('.draft-page__toolbar .e2-action-chip', { hasText: 'Edit' })).toHaveCount(0)

    await guest.goto(`/node/${draftId}`)
    await guest.waitForLoadState('load')
    await expect(guest.locator('body')).not.toContainText(text)
    await demo.note(reader, 'a guest opens the same address', 'They get none of the draft\'s text (guests see no drafts).')
  }, { cleanup })
})
