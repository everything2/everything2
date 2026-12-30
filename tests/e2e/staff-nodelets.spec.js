const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Nodelets for editors and admins (Master Control, Neglected Drafts, For Review), as seen by a
 * member who is neither but has them in their saved list (#4859, #4861).
 *
 * Their sidebar shows their other nodelets and nothing for these. In Settings the saved ones are
 * still listed; once removed, one isn't offered again, and saving keeps the rest.
 *
 * User: normaluser6 (pw "blah"); no other spec uses them. The harness sets their nodelet list and
 * puts it back after.
 * Watch: `./tools/e2e-demo.sh staff-nodelets`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const EPICENTER = 262
const MASTER_CONTROL = 1687135
const NEGLECTED_DRAFTS = 2051342
const FOR_REVIEW = 2068913

test('a member who is not staff has a sidebar without the staff nodelets', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const member = await demo.actor(browser, 'normaluser6 (a member)', '#38495e')
  const { page } = member
  let saved

  const setNodelets = (list, why) => demo.shell(member,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser6", "user"); my $v = Everything::Settings->of($u); ` +
    `print "was=", ($v->{nodelets} // ""), " "; $v->{nodelets} = "${list}"; Everything::Settings->save($u, $v); print "done"'`,
    why, { result: (o) => o.replace(/was=\S* /, '').trim() })
  const cleanup = async () => {
    if (saved !== undefined) await setNodelets(saved, 'puts normaluser6\'s nodelets back')
  }

  await demo.scenario('staff-nodelets', [member], async () => {
    const out = await setNodelets([EPICENTER, MASTER_CONTROL, NEGLECTED_DRAFTS, FOR_REVIEW].join(','),
      'gives normaluser6 Epicenter and the three staff nodelets')
    const was = /was=(\S*) /.exec(out)
    expect(was, 'the harness read the starting nodelets').toBeTruthy()
    saved = was[1]

    await loginAs(page, 'normaluser6', 'blah')
    await demo.step(page, 'looks at their sidebar')
    await page.goto('/')
    const epicenter = page.locator('#epicenter')
    await expect(epicenter, 'their other nodelet is there').toBeVisible({ timeout: 10000 })
    expect(await page.evaluate(() => window.e2.nodeletorder), 'the staff nodelets are on their list')
      .toEqual(expect.arrayContaining(['master_control', 'neglected_drafts', 'for_review']))
    await page.waitForLoadState('networkidle', { timeout: 10000 }).catch(() => {}) // nodelets load on demand
    await expect(page.getByText('Client Error!'), 'nothing in the sidebar failed').toHaveCount(0)
    const titled = (name) => page.locator('h2', { hasText: name })
    await expect(titled('Epicenter')).toHaveCount(1)
    for (const name of ['Master Control', 'Neglected Drafts', 'For Review']) {
      await expect(titled(name), `no ${name}`).toHaveCount(0)
    }
    await demo.show(epicenter)

    await demo.step(page, 'removes Master Control in Settings')
    await page.goto('/title/Settings#nodelets')
    const active = page.locator('.settings-spacing-bottom-md')
    const row = active.getByText('Master Control', { exact: true })
    await expect(row, 'it is in their saved list').toBeVisible({ timeout: 10000 })
    await demo.click(row.locator('xpath=ancestor::div[.//button][1]').locator('button').last())
    await expect(row).toHaveCount(0)

    const offered = page.locator('.settings-nodelets-grid')
    await expect(offered, 'other nodelets are offered').toContainText('+ Random Nodes', { timeout: 10000 })
    await expect(offered, 'Master Control is not').not.toContainText('Master Control')
    await demo.show(offered)

    await demo.step(page, 'saves')
    const response = page.waitForResponse((r) => r.url().includes('/api/nodelets') && r.request().method() === 'POST', { timeout: 10000 })
    await demo.click(page.getByRole('button', { name: 'Save Changes' }).first())
    expect((await (await response).json()).success).toBe(1)
    const { nodelets } = await (await page.request.get('/api/nodelets')).json()
    expect(nodelets.map((n) => n.node_id), 'the rest of the list is kept').toEqual([EPICENTER, NEGLECTED_DRAFTS, FOR_REVIEW])
  }, { cleanup })
})
