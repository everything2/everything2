const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * New Logs lists daylogs that are kept out of New Writeups (#3350).
 *
 * A daylog is published with "Don't show in New Writeups" ticked, as the form suggests. Another
 * member, with both nodelets in their sidebar, finds it in New Logs and not in New Writeups.
 *
 * Users: two throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed after with all
 * they wrote. The day is in a far-off year, so it's never a real daylog. Desktop: the point is two
 * sidebar nodelets.
 * Watch: `./tools/e2e-demo.sh new-logs`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const NEW_LOGS = 1923735
const NEW_WRITEUPS = 263

test('a daylog kept out of New Writeups is in New Logs', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const writer = await demo.actor(browser, 'a member who keeps a daylog', '#2f6f8f', { device: 'desktop' })
  const reader = await demo.actor(browser, 'another member', '#38495e', { device: 'desktop' })
  const both = [writer, reader]
  const n = Date.now() % 1e6
  const names = [`e2e_tmp_lgw${n}`, `e2e_tmp_lgr${n}`]
  const day = `December 22, ${3000 + n}`

  const cleanup = async () => {
    await demo.shell(both, `${MEMBER_TOOL} remove ${names.join(' ')}`,
      'removes both members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })
    await demo.shell(both, `${PERL} 'initEverything("everything"); my $e = $DB->getNode("${day}", "e2node"); $DB->nukeNode($e, -1, 1, 1) if $e; Everything::Node::writeup->refresh_new_writeups; print "removed"'`,
      'removes the day', { result: (o) => o.trim() })
  }

  await demo.scenario('new-logs', both, async () => {
    await demo.shell(both, names.map((name) => `${MEMBER_TOOL} create ${name}`).join(' && '), 'makes two members',
      { result: () => names.join(', ') })
    await Promise.all([loginAs(writer.page, names[0], 'blah'), loginAs(reader.page, names[1], 'blah')])
    const saved = await reader.page.request.post('/api/nodelets', { data: { nodelet_ids: [NEW_LOGS, NEW_WRITEUPS] } })
    expect((await saved.json()).success, 'both nodelets are in the sidebar').toBeTruthy()
    await Promise.all([writer.page.goto('/'), reader.page.goto('/')]) // warm workers, the way members arrive

    const made = await (await writer.page.request.post('/api/drafts', {
      data: { title: day, doctext: '<p>Quiet day. Wrote this, had some tea, and went for a walk.</p>' }
    })).json()
    await demo.step(writer.page, `publishes a daylog, "${day}"`)
    await writer.page.goto(`/node/${made.draft.node_id}`)
    await demo.click(writer.page.getByTitle('Publish this draft'))
    const hide = writer.page.locator('.publish-modal-checkbox')
    await expect(hide, 'kept out of New Writeups, as suggested for daylogs').toBeChecked({ timeout: 10000 })
    await expect(writer.page.locator('.publish-modal-select'), 'the types have loaded').not.toHaveValue('', { timeout: 10000 })
    await demo.show(writer.page.locator('.publish-modal-checkbox-label'))
    await demo.click(writer.page.locator('.publish-modal-submit-btn'))
    await writer.page.waitForURL((url) => url.pathname.startsWith('/title/'), { timeout: 15000 })
    await expect(writer.page.locator(`article#writeup_${made.draft.node_id}`)).toBeVisible({ timeout: 15000 })

    await demo.step(reader.page, 'reloads and looks at New Logs')
    await reader.page.reload()
    const logs = reader.page.locator('#new_logs')
    const writeups = reader.page.locator('#new_writeups')
    const entry = logs.locator('.infolist li', { hasText: day })
    await expect(entry, 'the daylog is in New Logs').toBeVisible({ timeout: 10000 })
    await demo.show(entry)
    await expect(writeups.locator('li').first(), 'New Writeups has loaded').toBeVisible({ timeout: 10000 })
    await expect(writeups.locator('li', { hasText: day }), '... without it').toHaveCount(0)
    await demo.step(reader.page, 'and New Writeups leaves it out')
    await demo.show(writeups)
  }, { cleanup })
})
