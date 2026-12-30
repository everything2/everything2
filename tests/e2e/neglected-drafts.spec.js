const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor keeps an eye on drafts up for review with the Neglected Drafts nodelet.
 *
 * With the nodelet in their sidebar, the editor sees the drafts that have waited longest for an
 * editor or for their author, each with how many days it has waited.
 *
 * User: genericeditor (pw "blah", Content Editors). The harness adds the nodelet to their sidebar
 * and puts their nodelet list back after. Members who aren't editors: staff-nodelets.spec.js.
 * Watch: `./tools/e2e-demo.sh neglected-drafts`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const NEGLECTED_DRAFTS = 2051342

test('an editor sees neglected drafts in their sidebar', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const editor = await demo.actor(browser, 'genericeditor (an editor)', '#2f6f8f')
  const { page } = editor
  let saved

  const cleanup = async () => {
    if (saved === undefined) return
    await demo.shell(editor,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("genericeditor", "user"); ` +
      `my $v = Everything::Settings->of($u); $v->{nodelets} = "${saved}"; Everything::Settings->save($u, $v); print "restored"'`,
      'puts genericeditor\'s nodelets back', { result: (o) => o.trim() })
  }

  await demo.scenario('neglected-drafts', [editor], async () => {
    const out = await demo.shell(editor,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("genericeditor", "user"); my $v = Everything::Settings->of($u); ` +
      `print "was=", ($v->{nodelets} // ""), " "; $v->{nodelets} = join(",", grep { $_ && $_ != ${NEGLECTED_DRAFTS} } split /,/, ($v->{nodelets} // "")) . ",${NEGLECTED_DRAFTS}"; ` +
      `Everything::Settings->save($u, $v); print "added Neglected Drafts"'`,
      'adds Neglected Drafts to genericeditor\'s sidebar', { result: (o) => o.replace(/was=\S* /, '').trim() })
    const was = /was=(\S*) /.exec(out)
    expect(was, 'the harness read the starting nodelets').toBeTruthy()
    saved = was[1]

    await loginAs(page, 'genericeditor', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'looks at Neglected Drafts in the sidebar')
    const nodelet = page.locator('.nodelet', { has: page.getByRole('heading', { name: 'Neglected Drafts' }) })
      .or(page.locator('[id*="neglected" i], [class*="neglected" i]')).first()
    await expect(nodelet, 'the nodelet is in the sidebar').toBeVisible({ timeout: 10000 })
    const entry = nodelet.locator('li', { hasText: /days\]/ }).first()
    await expect(entry, 'it lists a draft and how long it has waited').toBeVisible({ timeout: 10000 })
    await demo.show(nodelet)
  }, { cleanup })
})
