const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member edits one of their writeups in place.
 *
 * The member opens their writeup, clicks the Edit button, adds a sentence in the editor and clicks
 * Update. After a reload the writeup shows the new sentence.
 *
 * User: normaluser16 (pw "blah"); no other spec uses them. The harness makes the e2node and the
 * writeup before, and removes them after.
 * Watch: `./tools/e2e-demo.sh edit-writeup`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a member edits their writeup', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser16 (a member)', '#38495e')
  const { page } = member
  const title = `Editing check ${Date.now() % 1e9}`
  const added = `An added sentence ${Date.now() % 1e6}.`
  let e2nodeId, writeupId

  const cleanup = async () => {
    if (!e2nodeId) return
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); ` +
      `for my $id (${writeupId || 0}, ${e2nodeId}) { my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } print "removed"'`,
      'removes the e2node and the writeup', { result: (out) => out.trim() })
  }

  await demo.scenario('edit-writeup', [member], async () => {
    const out = await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser16", "user"); ` +
      `my $thing = $DB->getNode("thing", "writeuptype"); ` +
      `my $e = $DB->insertNode("${title}", "e2node", $u, {}, 1); ` +
      `my $w = $DB->insertNode("${title} (thing)", "writeup", $u, { parent_e2node => $e, wrtype_writeuptype => $thing->{node_id}, ` +
      `doctext => "<p>The first version of this writeup.</p>" }, 1); ` +
      `$DB->insertIntoNodegroup($DB->getNodeById($e), -1, $w); print "e2node=$e writeup=$w"'`,
      'gives normaluser16 a writeup', { result: (o) => o.trim() })
    e2nodeId = Number((/e2node=(\d+)/.exec(out) || [])[1])
    writeupId = Number((/writeup=(\d+)/.exec(out) || [])[1])
    expect(writeupId, 'the writeup is made').toBeGreaterThan(0)

    await loginAs(page, 'normaluser16', 'blah')
    await page.goto('/') // warm worker, the way members arrive
    await page.goto(`/node/${writeupId}`)
    await expect(page.getByText('The first version of this writeup.')).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'clicks Edit')
    await demo.click(page.getByTitle('Edit your writeup'))
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })

    await demo.step(page, 'adds a sentence')
    await editor.click()
    await page.keyboard.press('Control+End')
    await page.keyboard.press('Enter')
    await page.keyboard.type(added)

    await demo.step(page, 'clicks Update')
    const saved = page.waitForResponse((r) => r.url().includes(`/api/writeups/${writeupId}/action/update`), { timeout: 10000 })
    await demo.click(page.getByRole('button', { name: 'Update' }))
    const body = await (await saved).json()
    expect(body.node_id, 'the edit is saved').toBe(writeupId)

    await demo.step(page, 'reloads the page')
    await page.reload()
    const sentence = page.getByText(added)
    await expect(sentence, 'the new sentence is in the writeup').toBeVisible({ timeout: 10000 })
    await expect(page.getByText('The first version of this writeup.')).toBeVisible()
    await demo.show(sentence)
  }, { cleanup })
})
