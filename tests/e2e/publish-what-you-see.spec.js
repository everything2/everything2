const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * What a member publishes is what's on their screen, where they said it should go.
 *
 * On an e2node called "... (planet)" a member writes a writeup with a link made by the [link]
 * button, and publishes it: they land back on that e2node, and the link is a link. Then, on the
 * Drafts page, they open a draft, rename it, add a sentence and go straight to "Publish...": the
 * form has the new title, Publish waits until the writeup types have loaded, and the writeup has the
 * new sentence.
 *
 * User: normaluser24 (pw "blah"). The nodeshell and the draft are made through the API as the
 * member; the harness removes everything after.
 * Watch: `./tools/e2e-demo.sh publish-what-you-see`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a member publishes what they see', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const member = await demo.actor(browser, 'normaluser24 (a member)', '#38495e')
  const { page } = member
  const stamp = Date.now() % 1e9
  const planet = `Seen ${stamp} (planet)`
  const moon = `Seen ${stamp} (moon)`

  const cleanup = () => demo.shell(member,
    `${PERL} 'initEverything("everything"); ` +
    `for my $id (@{ $DB->{dbh}->selectcol_arrayref("SELECT node_id FROM node WHERE title LIKE \\"Seen ${stamp}%\\" ORDER BY type_nodetype DESC") }) ` +
    `{ my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } print "removed"'`,
    'removes the nodeshells, the draft and the writeups', { result: (out) => out.trim() })

  // Publishing takes them to the e2node
  const publishedAt = async (title, press) => {
    const landed = page.waitForURL((url) => url.pathname === `/title/${encodeURIComponent(title)}`, { timeout: 15000 })
    await press()
    await landed
    await expect(page.locator('h1').first()).toContainText(title, { timeout: 15000 })
    return page.locator('.writeup', { hasText: 'normaluser24' }).first()
  }

  await demo.scenario('publish-what-you-see', [member], async () => {
    await loginAs(page, 'normaluser24', 'blah')
    await page.goto('/')
    const made = await (await page.request.post('/api/node/create', { data: { type: 'e2node', title: planet } })).json()
    expect(made.success, 'the nodeshell is made').toBeTruthy()
    const draft = await (await page.request.post('/api/drafts', { data: { title: `Seen ${stamp} first title`, doctext: '<p>The first sentence.</p>' } })).json()
    expect(draft.success, 'the draft is made').toBeTruthy()

    await demo.step(page, `opens "${planet}" and writes a writeup`)
    await page.goto(`/node/${made.node_id}`)
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })
    await editor.click()
    await page.keyboard.type('It has rings. For more, see ')

    await demo.step(page, 'adds a link with the [link] button')
    await demo.click(page.locator('.inline-editor').getByTitle(/Insert E2 Link/))
    const dialog = page.getByRole('dialog', { name: 'Insert E2 Link' })
    await dialog.locator('input').nth(0).fill('Everything2 Help')
    await dialog.locator('input').nth(1).fill('the help')
    await demo.click(dialog.getByRole('button', { name: /insert/i }))

    await demo.step(page, 'clicks Publish')
    const publish = page.locator('.inline-editor-publish-row').getByRole('button', { name: 'Publish' })
    await expect(publish).toBeEnabled({ timeout: 10000 })
    const first = await publishedAt(planet, () => demo.click(publish))
    const link = first.locator('a', { hasText: 'the help' })
    await expect(link, 'the link is a link').toHaveAttribute('href', '/title/Everything2%20Help', { timeout: 10000 })
    await demo.show(first)

    await demo.step(page, 'opens a draft, renames it and adds a sentence')
    await page.goto('/title/Drafts')
    await demo.click(page.locator('.editor-beta-draft-card-body', { hasText: `Seen ${stamp} first title` }))
    await page.getByPlaceholder('Enter draft title...').fill(moon)
    const text = page.locator('.tiptap.e2-editor-content')
    await text.click()
    await page.keyboard.press('Control+End')
    await page.keyboard.type(' And one more, just now.')
    await demo.show(text)

    await demo.step(page, 'goes straight to Publish..., on a slow connection')
    let typesArrive
    const slow = new Promise((resolve) => { typesArrive = resolve })
    await page.route(/\/api\/writeuptypes/, async (route) => { await slow; await route.continue() })
    await demo.click(page.getByRole('button', { name: 'Publish...' }))
    const form = page.getByRole('dialog', { name: 'Publish Draft' })
    await expect(form.getByPlaceholder(/e2node title/i), 'the form has the new title').toHaveValue(moon, { timeout: 10000 })
    await demo.show(form)
    const go = form.getByRole('button', { name: /^Publish/ })
    await expect(go, 'Publish waits for the writeup types').toBeDisabled()
    typesArrive()
    await expect(go).toBeEnabled({ timeout: 10000 })
    const second = await publishedAt(moon, () => demo.click(go))
    await expect(second, 'the writeup has the new sentence').toContainText('The first sentence. And one more, just now.', { timeout: 10000 })
    await demo.show(second)
  }, { cleanup })
})
