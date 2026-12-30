const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A developer browses nodes by type with List Nodes of Type.
 *
 * They pick a node type and sort the list of its nodes by title.
 *
 * User: genericdev (pw "blah", edev). Picking a type saves it as their default; the harness
 * puts their saved type back after.
 * Watch: `./tools/e2e-demo.sh list-nodes-of-type`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a developer lists the nodes of a type', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const dev = await demo.actor(browser, 'genericdev (a developer)', '#2f6f8f')
  const { page } = dev
  let saved

  const cleanup = async () => {
    if (saved === undefined) return
    await demo.shell(dev,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("genericdev", "user"); my $v = Everything::Settings->of($u); ` +
      `if ("${saved}" eq "") { delete $v->{ListNodesOfType_Type} } else { $v->{ListNodesOfType_Type} = "${saved}" } ` +
      `Everything::Settings->save($u, $v); print "restored"'`,
      "puts genericdev's saved type back", { result: (o) => o.trim() })
  }

  await demo.scenario('list-nodes-of-type', [dev], async () => {
    const out = await demo.shell(dev,
      `${PERL} 'initEverything("everything"); my $v = Everything::Settings->of($DB->getNode("genericdev", "user")); print "was=", ($v->{ListNodesOfType_Type} // ""), " "'`,
      "notes genericdev's saved type", { result: () => 'noted' })
    saved = /was=(\S*) /.exec(out)[1]

    await loginAs(page, 'genericdev', 'blah')
    await page.goto('/') // warm worker
    await page.goto('/title/List+Nodes+of+Type')

    const typeSelect = page.locator('.list-nodes-of-type__select').first()
    await expect(typeSelect).toBeVisible({ timeout: 10000 })
    await demo.step(page, 'picks the nodetype type')
    const listed = page.waitForResponse((r) => r.url().includes('/api/list_nodes/list'), { timeout: 10000 })
    await typeSelect.selectOption({ label: 'nodetype' })
    expect((await listed).status()).toBe(200)

    await demo.step(page, 'sorts by title')
    const sorted = page.waitForResponse((r) => r.url().includes('sort1=nameA'), { timeout: 10000 })
    await page.locator('.list-nodes-of-type__select').nth(1).selectOption('nameA')
    await sorted

    const table = page.locator('.list-nodes-of-type__table')
    await expect(table, 'the nodes of the type are listed').toBeVisible({ timeout: 10000 })
    await expect(table.getByRole('link', { name: 'nodetype', exact: true }).first(), 'including nodetype itself').toBeVisible()
    await expect(page.locator('.list-nodes-of-type__result-info')).toContainText(/Found \d+ nodes/)
    await demo.show(table)
  }, { cleanup })
})
