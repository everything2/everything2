const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Simple Usergroup Editor, as a group's owner (#4844): a member who isn't staff opens the page,
 * picks the group they own, adds one member and removes another, and both changes hold after a
 * reload.
 *
 * User: normaluser10 (pw "blah"); no other spec uses them. Setup (harness): a usergroup they own,
 * with normaluser21 in it. Cleanup removes the group.
 * Watch: `./tools/e2e-demo.sh usergroup-editor-owner`.
 */
test('a group owner edits their usergroup', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const owner = await demo.actor(browser, 'normaluser10 (owns the group)', '#38495e')
  const { page } = owner
  const title = `Owned group ${Date.now()}`
  let groupId

  const perl = (code) =>
    `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e 'initEverything("development-docker"); ${code}'`

  const cleanup = async () => {
    if (!groupId) return
    await demo.shell(owner, perl(`$DB->nukeNode($DB->getNodeById(${groupId}, "force"), -1, 1, 1); print "removed"`),
      'removes the test group', { result: (o) => o.trim() })
  }

  const row = (name) => page.locator('.simple-usergroup-editor__member-table tbody tr', { hasText: name })

  await demo.scenario('usergroup-editor-owner', [owner], async () => {
    const out = await demo.shell(owner,
      perl(
        `my $g = $DB->insertNode("${title}", "usergroup", $DB->getNode("root", "user"), {}, 1); ` +
          'my @m = map { $DB->getNode($_, "user")->{node_id} } qw(normaluser10 normaluser21); ' +
          '$DB->insertIntoNodegroup($DB->getNodeById($g, "force"), -1, [@m]); ' +
          '$DB->setNodeParam($DB->getNodeById($g, "force"), "usergroup_owner", $m[0]); print $g'
      ),
      'makes a usergroup owned by normaluser10, with normaluser21 in it', { result: (o) => `node ${o.trim()}` })
    groupId = out.trim()

    await loginAs(page, 'normaluser10', 'blah')
    await page.goto('/title/simple+usergroup+editor')
    const link = page.locator('.simple-usergroup-editor__list a', { hasText: title })
    await expect(link, 'their group is listed').toBeVisible({ timeout: 10000 })
    await demo.step(page, 'opens Simple Usergroup Editor: the group they own is listed')
    await demo.show(link)

    await demo.step(page, 'picks the group')
    await demo.click(link)
    await expect(row('normaluser21')).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'ticks normaluser21 to remove, adds normaluser19, and updates the group')
    await demo.click(row('normaluser21').locator('input[type="checkbox"]'))
    await page.locator('.simple-usergroup-editor__textarea').fill('normaluser19')
    await demo.click(page.locator('.simple-usergroup-editor__button'))
    const message = page.locator('.simple-usergroup-editor__message')
    await expect(message).toHaveText('Added: normaluser19. Removed: normaluser21.', { timeout: 10000 })
    await demo.show(message)

    await demo.step(page, 'reloads: the changes are saved')
    await page.reload()
    await expect(row('normaluser19')).toBeVisible({ timeout: 10000 })
    await expect(row('normaluser10')).toBeVisible()
    await expect(row('normaluser21')).toHaveCount(0)
    await demo.show(row('normaluser19'))
  }, { cleanup })
})
