const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member writes a writeup on an e2node page and publishes it.
 *
 * The member opens a new nodeshell, writes in the page's editor, picks a writeup type and clicks
 * Publish. It takes them back to the e2node, where the writeup is there under their name, with its
 * [link] made into a link.
 *
 * User: normaluser15 (pw "blah"); no other spec uses them. The nodeshell is made through the API
 * as the member, the way "Nothing Found" makes one; the harness removes it and the writeup after.
 * Watch: `./tools/e2e-demo.sh publish-writeup`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a member publishes a writeup from an e2node page', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser15 (a member)', '#38495e')
  const { page } = member
  const title = `Publishing check ${Date.now() % 1e9}` // digits keep the title's search words short
  const text = `A short writeup about publishing, filed under ${title}.`
  const linked = 'Everything2 Help'
  let e2nodeId

  const cleanup = async () => {
    if (!e2nodeId) return
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $e = $DB->getNodeById(${e2nodeId}, "force") or exit; ` +
      `for my $id (@{ $DB->{dbh}->selectcol_arrayref("SELECT writeup_id FROM writeup WHERE parent_e2node = ${e2nodeId}") }) ` +
      `{ $DB->nukeNode($DB->getNodeById($id, "force"), -1, 1, 1) } $DB->nukeNode($e, -1, 1, 1); print "removed"'`,
      'removes the nodeshell and its writeup', { result: (out) => out.trim() })
  }

  await demo.scenario('publish-writeup', [member], async () => {
    await loginAs(page, 'normaluser15', 'blah')
    await page.goto('/') // warm worker, the way members arrive
    const made = await (await page.request.post('/api/node/create', { data: { type: 'e2node', title } })).json()
    expect(made.success, 'the nodeshell is made').toBeTruthy()
    e2nodeId = made.node_id

    await demo.step(page, `opens the new nodeshell "${title}" and writes a writeup`)
    await page.goto(`/node/${e2nodeId}`)
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })
    await editor.click()
    await page.keyboard.type(`${text} See [${linked}].`)
    const typeSelect = page.locator('.inline-editor-publish-row select.inline-editor-select').first()
    await typeSelect.selectOption({ label: 'thing' })

    await demo.step(page, 'clicks Publish')
    const published = page.waitForResponse((r) => /\/api\/drafts\/\d+\/publish/.test(r.url()), { timeout: 15000 })
    const landed = page.waitForURL((url) => url.pathname.startsWith('/title/'), { timeout: 15000 })
    await demo.click(page.locator('.inline-editor-publish-row').getByRole('button', { name: 'Publish' }))
    expect((await published).status(), 'the draft is published').toBe(200)

    await demo.step(page, 'lands back on the e2node')
    await landed // publishing takes the member back to the e2node
    await expect(page.locator('h1').first()).toContainText(title, { timeout: 15000 })
    const writeup = page.locator('.writeup', { hasText: text }).first()
    await expect(writeup, 'their writeup is on the e2node').toBeVisible({ timeout: 15000 })
    await expect(writeup, 'under their name').toContainText('normaluser15')
    const link = writeup.locator('a.e2-link', { hasText: linked })
    await expect(link, 'the [link] is a link').toHaveAttribute('href', `/title/${encodeURIComponent(linked)}`)
    await demo.show(writeup)
  }, { cleanup })
})
