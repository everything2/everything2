const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * "Don't tell anyone when I was last here": a member ticks it in Settings > Advanced. Another
 * member opening their homenode no longer sees "last seen"; an editor still does.
 *
 * Users: normaluser19 (the member) and normaluser21 (another member), pw "blah", whom no other
 * spec uses; genericeditor (pw "blah") only views. Cleanup turns the setting back off.
 * Watch: `./tools/e2e-demo.sh last-seen-setting`.
 */
test('a member hides when they were last here', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser19 (hides it)', '#38495e')
  const other = await demo.actor(browser, 'normaluser21 (a member)', '#2f6f8f')
  const editor = await demo.actor(browser, 'genericeditor (an editor)', '#6a4c93')
  const LABEL = "Don't tell anyone when I was last here"

  const perl = (code) =>
    `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e '${code}'`
  const resetVar =
    'initEverything("development-docker"); my $u = $DB->getNodeById($DB->getNode("normaluser19", "user")->{node_id}, "force"); ' +
    'my $v = Everything::Settings->of($u); $v->{hidelastseen} = 0; Everything::Settings->save($u, $v); $DB->updateNode($u, -1); print "off"'

  const lastSeen = (page) => page.locator('dt', { hasText: 'last seen' })
  const userSince = (page) => page.locator('dt', { hasText: 'user since' })
  const openHomenode = async (page) => {
    await page.goto('/user/normaluser19')
    await expect(userSince(page)).toBeVisible({ timeout: 10000 }) // the profile has loaded
  }

  const cleanup = async () => {
    await demo.shell(member, perl(resetVar), 'turns the setting back off', { result: (o) => o.trim() })
  }

  await demo.scenario('last-seen-setting', [member, other, editor], async () => {
    await demo.shell(member, perl(resetVar), 'starts with the setting off', { result: (o) => o.trim() })
    await Promise.all([
      loginAs(member.page, 'normaluser19', 'blah'),
      loginAs(other.page, 'normaluser21', 'blah'),
      loginAs(editor.page, 'genericeditor', 'blah'),
    ])
    await Promise.all([member.page.goto('/'), editor.page.goto('/')]) // warm workers

    await demo.step(other.page, "opens normaluser19's homenode: \"last seen\" is shown")
    await openHomenode(other.page)
    await expect(lastSeen(other.page)).toBeVisible()
    await demo.show(lastSeen(other.page))

    await member.page.goto('/title/Settings#advanced')
    const label = member.page.locator(`label:has(strong:text("${LABEL}"))`)
    await expect(label).toBeVisible({ timeout: 10000 })
    await demo.step(member.page, `in Settings > Advanced, ticks "${LABEL}" and saves`)
    await demo.click(label)
    await expect(label.locator('input[type="checkbox"]')).toBeChecked()
    await demo.click(member.page.locator('button:has-text("Save Changes"):not([disabled])'))
    await expect(member.page.locator('button:has-text("Save Changes")[disabled]')).toBeVisible({ timeout: 10000 })

    await demo.step(other.page, 'opens the homenode again: no "last seen"')
    await openHomenode(other.page)
    await expect(lastSeen(other.page)).toHaveCount(0)
    await demo.show(userSince(other.page))

    await demo.step(editor.page, 'an editor opens it: "last seen" is shown')
    await openHomenode(editor.page)
    await expect(lastSeen(editor.page)).toBeVisible()
    await demo.show(lastSeen(editor.page))
  }, { cleanup })
})
