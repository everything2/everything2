const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A link stays a link when its text is italic (#5037), and a homenode's count of C!s spent opens the
 * Cool Archive with that member's C!s (#5038).
 *
 * User: normaluser23 (pw "blah"). The nodeshell is made through the API as the member; the harness
 * removes it and the writeup after. normaluser5's C!s come from the seeds.
 * Watch: `./tools/e2e-demo.sh links-and-lists`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an italic link stays a link, and a homenode opens its C!s', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const member = await demo.actor(browser, 'normaluser23 (a member)', '#38495e')
  const { page } = member
  const title = `Ships ${Date.now() % 1e9}`
  const wait = { timeout: 15000 }

  const cleanup = () => demo.shell(member,
    `${PERL} 'initEverything("everything"); ` +
    `for my $id (@{ $DB->{dbh}->selectcol_arrayref("SELECT node_id FROM node WHERE title LIKE \\"${title}%\\" ORDER BY type_nodetype DESC") }) ` +
    `{ my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } print "removed"'`,
    'removes the nodeshell and the writeup', { result: (out) => out.trim() })

  await demo.scenario('links-and-lists', [member], async () => {
    await loginAs(page, 'normaluser23', 'blah')
    const made = await (await page.request.post('/api/node/create', { data: { type: 'e2node', title } })).json()
    expect(made.success, 'the nodeshell is made').toBeTruthy()
    await page.goto(`/node/${made.node_id}`)

    await demo.step(page, 'writes a line with a link in it')
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor(wait)
    await editor.click()
    await page.keyboard.type('From a book about the ')
    await demo.click(page.locator('.inline-editor').getByTitle(/Insert E2 Link/))
    const dialog = page.getByRole('dialog', { name: 'Insert E2 Link' })
    await dialog.locator('input').nth(0).fill('Age of Sail')
    await demo.click(dialog.getByRole('button', { name: /insert/i }))

    await demo.step(page, 'makes the whole line italic, and publishes it')
    await editor.click()
    await page.keyboard.press('Control+a')
    await page.keyboard.press('Control+i')
    await expect(editor.locator('e2link em')).toHaveText('Age of Sail', wait)
    await demo.show(editor)
    const publish = page.locator('.inline-editor-publish-row').getByRole('button', { name: 'Publish' })
    await expect(publish).toBeEnabled(wait)
    const landed = page.waitForURL((url) => url.pathname === `/title/${encodeURIComponent(title)}`, wait)
    await demo.click(publish)
    await landed

    const link = page.locator('.writeup a', { hasText: 'Age of Sail' }).first()
    await expect(link, 'the link is a link').toHaveAttribute('href', '/title/Age%20of%20Sail', wait)
    await expect(link.locator('em'), '  and still italic').toHaveText('Age of Sail')
    await demo.step(page, 'the link works, and is still italic')
    await demo.show(link)

    await page.goto('/user/normaluser5')
    await demo.step(page, "opens a member's homenode and clicks their C!s spent")
    await demo.click(page.locator('dt', { hasText: 'C!s spent' }).locator('xpath=following-sibling::dd[1]').locator('a'))
    const rows = page.locator('.cool-archive__table tbody tr')
    await expect(rows.first()).toBeVisible(wait)
    await expect(page.locator('#cool-archive-user')).toHaveValue('normaluser5')
    const cooledBy = await rows.locator('td:last-child').allTextContents()
    expect([...new Set(cooledBy.map((t) => t.trim()))], 'every C! listed is theirs').toEqual(['normaluser5'])
    await demo.step(page, "the Cool Archive lists that member's C!s")
    await demo.show(page.locator('.cool-archive__table'))
  }, { cleanup })
})
