const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs, loginAsE2EEditor } = require('./fixtures/auth')

/**
 * Editors can edit any category; a public one is edited by editors only.
 *
 * A member makes a category, and e2e_editor, who has nothing to do with it, corrects its
 * description from the category page. On a public category (maintained by Guest User) the member
 * has no Edit button, and the editor does.
 *
 * Users: e2e_editor, and a throwaway e2e_tmp_* member (tools/e2e-member.pl, pw "blah").
 * Watch: `./tools/e2e-demo.sh category-editors` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e`

test('an editor edits any category, and only editors edit a public one', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const editor = await demo.actor(browser, 'e2e_editor', '#38495e')
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const both = [editor, member]
  const n = Date.now() % 1e6
  const name = `e2e_tmp_cat${n}`
  let own, open

  const cleanup = async () => {
    if (own) {
      await demo.shell(both, `${PERL} 'initEverything("everything"); for my $id (${own}, ${open}) { my $c = $DB->getNodeById($id, "force") or next; $DB->nukeNode($c, -1, 1, 1) } print "removed"'`,
        'removes the two categories', { result: (o) => o.trim() })
    }
    await demo.shell(both, `${MEMBER_TOOL} remove ${name}`, 'removes the test member', { result: (o) => o.trim() })
  }
  const description = (page) => page.locator('.category-display__description-box')
  const editButton = (page) => page.locator('.category-display__edit-button')

  await demo.scenario('category-editors', both, async () => {
    await demo.shell(both, `${MEMBER_TOOL} create ${name}`, 'makes a member', { result: () => name })
    const made = await demo.shell(both,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${name}", "user"); my $g = $DB->getNodeById($Everything::CONF->guest_user); ` +
      `print join " ", $DB->insertNode("Tea houses ${n}", "category", $u, { doctext => "<p>Plases to drink tea.</p>" }, 1), ` +
      `$DB->insertNode("Rainy days ${n}", "category", $g, { doctext => "<p>Anyone can add to this.</p>" }, 1)'`,
      "makes the member's category and a public one", { result: (o) => o.trim() })
    ;[own, open] = made.trim().split(' ').map(Number)
    expect(open, 'both categories').toBeGreaterThan(0)
    await Promise.all([loginAsE2EEditor(editor.page), loginAs(member.page, name, 'blah')])
    await Promise.all([editor.page.goto('/'), member.page.goto('/')]) // warm workers

    await demo.step(member.page, 'opens their category')
    await member.page.goto(`/node/${own}`)
    await expect(description(member.page)).toHaveText('Plases to drink tea.', { timeout: 10000 })
    await expect(editButton(member.page), 'the owner can edit it').toBeVisible()
    await demo.show(description(member.page))

    await demo.step(editor.page, "opens the member's category and clicks Edit")
    await editor.page.goto(`/node/${own}`)
    await demo.click(editButton(editor.page))
    const text = editor.page.locator('.category-edit .ProseMirror')
    await expect(text).toContainText('Plases', { timeout: 15000 })
    await demo.step(editor.page, 'corrects the description and saves it')
    await text.click()
    await editor.page.keyboard.press('Control+A')
    await editor.page.keyboard.type('Places to drink tea.')
    const saved = editor.page.waitForResponse((r) => r.url().includes('/api/category/update'), { timeout: 10000 })
    await demo.click(editor.page.getByRole('button', { name: 'Save Description' }))
    expect((await (await saved).json()).success, 'the edit is accepted').toBeTruthy()
    await editor.page.waitForURL(`**/node/${own}`, { timeout: 10000 }) // it goes back there a moment later

    await demo.step(member.page, 'reloads their category')
    await member.page.reload()
    await expect(description(member.page), 'the correction is there').toHaveText('Places to drink tea.', { timeout: 10000 })
    await demo.show(description(member.page))

    await demo.step(member.page, 'opens a public category: no Edit button')
    await member.page.goto(`/node/${open}`)
    await expect(description(member.page)).toBeVisible({ timeout: 10000 })
    await expect(editButton(member.page)).toHaveCount(0)
    await demo.show(description(member.page))
    await demo.step(editor.page, 'opens the same one: editors can edit it')
    await editor.page.goto(`/node/${open}`)
    await expect(editButton(editor.page)).toBeVisible({ timeout: 10000 })
    await demo.show(editButton(editor.page))
  }, { cleanup })
})
