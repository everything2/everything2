const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor adds a firm link with a note, and the "See also" line at the top of the page shows the
 * note after the link (#5048), for visitors too, as does the tool when it's opened again. Then they correct the note (#5049), which visitors see too.
 *
 * Users: e2e_editor, and a visitor who isn't signed in. The two e2nodes are made through the API as the editor; the harness removes them.
 * Watch: `./tools/e2e-demo.sh see-also-notes`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('"See also" shows the note beside a firm link', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const editor = await demo.actor(browser, 'e2e_editor (an editor)', '#38495e')
  const visitor = await demo.actor(browser, 'a visitor, not signed in', '#2f6f8f')
  const { page } = editor
  const wait = { timeout: 10000 }
  const stamp = Date.now() % 1e9
  const [java, island] = [`Java ${stamp}`, `Java the island ${stamp}`]

  const cleanup = () => demo.shell(editor,
    `${PERL} 'initEverything("everything"); ` +
    `for my $id (@{ $DB->{dbh}->selectcol_arrayref("SELECT node_id FROM node WHERE title IN (\\"${java}\\", \\"${island}\\")") }) ` +
    `{ $DB->sqlDelete("firmlink_note", "from_node=$id"); my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } print "removed"'`,
    'removes the two e2nodes', { result: (out) => out.trim() })

  const openTool = async () => {
    await demo.click(page.locator('.e2node-tools-btn'))
    await demo.click(page.getByRole('button', { name: 'Firmlink', exact: true }).first())
    await expect(page.locator('.firmlink-panel')).toBeVisible(wait)
  }

  await demo.scenario('see-also-notes', [editor, visitor], async () => {
    await loginAs(page, 'e2e_editor', 'test123')
    const make = async (title) => (await (await page.request.post('/api/node/create', { data: { type: 'e2node', title } })).json()).node_id
    const [from, to] = [await make(java), await make(island)]
    expect(from && to, 'both e2nodes are made').toBeTruthy()
    await visitor.page.goto(`/node/${from}`)

    await page.goto(`/node/${from}`)
    await demo.step(page, 'opens the e2node tools and adds a firm link with a note')
    await openTool()
    await page.locator('#firmlink-to').fill(island)
    await page.locator('#firmlink-note').fill('for where the coffee grew')
    await demo.click(page.locator('.firmlink-panel .submit-button'))
    await expect(page.locator('.firmlink-item')).toContainText(`${island} for where the coffee grew`, wait)

    await page.reload()
    const seeAlso = page.locator('#firmlink')
    await expect(seeAlso, 'readers see the note').toHaveText(`See also: ${island} for where the coffee grew`, wait)
    await demo.step(page, 'reloads: "See also" shows the link and its note')
    await demo.show(seeAlso)

    await visitor.page.reload()
    const visitorSees = visitor.page.locator('#firmlink')
    await expect(visitorSees, 'so do visitors').toHaveText(`See also: ${island} for where the coffee grew`, wait)
    await demo.step(visitor.page, 'reloads: a visitor sees the same line')
    await demo.show(visitorSees)

    await demo.step(page, 'opens the tool again: the note is there too')
    await openTool()
    const listed = page.locator('.firmlink-item')
    await expect(listed, 'the tool shows the note').toContainText('for where the coffee grew', wait)
    await demo.show(listed)

    await demo.step(page, 'edits the note')
    await demo.click(listed.getByRole('button', { name: `Edit the note for ${island}` }))
    const note = page.getByLabel(`Note for ${island}:`)
    await expect(note, 'the note is there to edit').toHaveValue('for where the coffee grew', wait)
    await note.fill('for the place the coffee is named after')
    await demo.show(note)
    await demo.click(listed.getByRole('button', { name: 'Save' }))
    await expect(listed, 'the tool shows the new note').toContainText(`${island} for the place the coffee is named after`, wait)
    await demo.show(listed)

    await visitor.page.reload()
    await expect(visitorSees, 'visitors see the new note').toHaveText(`See also: ${island} for the place the coffee is named after`, wait)
    await demo.step(visitor.page, 'reloads: a visitor sees the new note')
    await demo.show(visitorSees)
  }, { cleanup })
})
