const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor keeps an eye on drafts up for review with the Neglected Drafts nodelet.
 *
 * With the nodelet in their sidebar, the editor sees the drafts that have waited longest for an
 * editor or for their author, each with how many days it has waited.
 *
 * A member who isn't an editor but has the nodelet just doesn't see it; the rest of their
 * sidebar is fine (#4859).
 *
 * Users: genericeditor (Content Editors) and normaluser30, used by no other spec (pw "blah"). The
 * harness adds the nodelet to their sidebars and puts their nodelet lists back after.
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
      `my $v = $APP->getVars($u); $v->{nodelets} = "${saved}"; Everything::setVars($u, $v); print "restored"'`,
      'puts genericeditor\'s nodelets back', { result: (o) => o.trim() })
  }

  await demo.scenario('neglected-drafts', [editor], async () => {
    const out = await demo.shell(editor,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("genericeditor", "user"); my $v = $APP->getVars($u); ` +
      `print "was=", ($v->{nodelets} // ""), " "; $v->{nodelets} = join(",", grep { $_ && $_ != ${NEGLECTED_DRAFTS} } split /,/, ($v->{nodelets} // "")) . ",${NEGLECTED_DRAFTS}"; ` +
      `Everything::setVars($u, $v); print "added Neglected Drafts"'`,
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

test('a member who is not an editor has a sidebar without it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const member = await demo.actor(browser, 'normaluser30 (a member)', '#38495e')
  const { page } = member
  const EPICENTER = 262
  let saved

  const setNodelets = (list, why) => demo.shell(member,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser30", "user"); my $v = $APP->getVars($u); ` +
    `print "was=", ($v->{nodelets} // ""), " "; $v->{nodelets} = "${list}"; Everything::setVars($u, $v); print "done"'`,
    why, { result: (o) => o.replace(/was=\S* /, '').trim() })
  const cleanup = async () => {
    if (saved !== undefined) await setNodelets(saved, 'puts normaluser30\'s nodelets back')
  }

  await demo.scenario('neglected-drafts-member', [member], async () => {
    const out = await setNodelets(`${EPICENTER},${NEGLECTED_DRAFTS}`, 'gives normaluser30 Epicenter and Neglected Drafts')
    const was = /was=(\S*) /.exec(out)
    expect(was, 'the harness read the starting nodelets').toBeTruthy()
    saved = was[1]

    await loginAs(page, 'normaluser30', 'blah')
    await demo.step(page, 'looks at their sidebar')
    await page.goto('/')
    const epicenter = page.locator('#epicenter')
    await expect(epicenter, 'their other nodelet is there').toBeVisible({ timeout: 10000 })
    expect(await page.evaluate(() => window.e2.nodeletorder), 'Neglected Drafts is on their list').toContain('neglected_drafts')
    await page.waitForLoadState('networkidle', { timeout: 10000 }).catch(() => {}) // nodelets load on demand
    await expect(page.getByText('Client Error!'), 'nothing in the sidebar failed').toHaveCount(0)
    await expect(page.getByRole('heading', { name: 'Neglected Drafts' })).toHaveCount(0)
    await demo.show(epicenter)
  }, { cleanup })
})
