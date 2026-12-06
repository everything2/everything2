const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor checks a member's account status from their homenode.
 *
 * When an account is locked, the homenode tells an editor so and names who locked it, and the
 * User Tools panel shows the same status.
 *
 * User: genericeditor (pw "blah", Content Editors). The harness locks normaluser12 (no other
 * spec uses them) for the run and unlocks them after.
 * Watch: `./tools/e2e-demo.sh locked-account-homenode`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const setLock = (to) =>
  `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser12", "user"); ` +
  `$u->{acctlock} = ${to}; $DB->updateNode($u, -1); print "acctlock=", $DB->getNodeById($u->{node_id}, "force")->{acctlock}'`

test('an editor sees who locked an account on its homenode', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const editor = await demo.actor(browser, 'genericeditor (an editor)', '#2f6f8f')
  const { page } = editor
  let locked = false

  const cleanup = async () => {
    if (!locked) return
    await demo.shell(editor, setLock(0), 'unlocks normaluser12', { result: (o) => o.trim() })
  }

  await demo.scenario('locked-account-homenode', [editor], async () => {
    const out = await demo.shell(editor,
      setLock('$DB->getNode("root", "user")->{node_id}'),
      'locks normaluser12 (locked by root)', { result: (o) => o.trim() })
    locked = true
    expect(out).not.toMatch(/acctlock=0\b/)

    await loginAs(page, 'genericeditor', 'blah')
    await page.goto('/') // warm worker

    await demo.step(page, "opens normaluser12's homenode")
    await page.goto('/user/normaluser12')
    const notice = page.locator('p', { hasText: 'Account locked' })
    await expect(notice, 'the homenode says the account is locked').toBeVisible({ timeout: 10000 })
    await expect(notice.getByRole('link', { name: 'root' }), 'and names who locked it').toBeVisible()
    await demo.show(notice)

    await demo.step(page, 'opens User Tools')
    await demo.click(page.locator('button[title="User Tools"]'))
    const status = page.locator('.status-locked')
    await expect(status, 'User Tools shows the account as locked').toBeVisible({ timeout: 10000 })
    await expect(status).toContainText('root')
    await demo.show(status)
  }, { cleanup })
})
