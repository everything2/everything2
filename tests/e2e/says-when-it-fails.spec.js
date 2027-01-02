const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A button that couldn't do its job says so, and removing someone from a usergroup asks first (#5231).
 *
 * A usergroup's owner loses their connection: clearing Recent Nodes and searching their drafts both say
 * that they didn't work. Back online, they click the × next to a member, change their mind, then do it.
 *
 * Users: throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed after with the group.
 * Watch: `./tools/e2e-demo.sh says-when-it-fails`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const RECENT_NODES = 1322699

test("a button that couldn't do its job says so", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const owner = await demo.actor(browser, "a group's owner", '#2f6f8f', { device: 'desktop' })
  const { page } = owner
  const n = Date.now() % 1e5
  const [boss, ann] = ['own', 'ann'].map((who) => `e2e_tmp_${who}${n}`)
  const group = `Tea circle ${n}`

  const cleanup = () => demo.shell(owner, `${MEMBER_TOOL} remove ${ann} ${boss}`,
    'removes the members and the group', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('says-when-it-fails', [owner], async () => {
    const out = await demo.shell(owner,
      `${MEMBER_TOOL} create ${boss} --new-usergroup "${group}" && ${MEMBER_TOOL} create ${ann} --usergroup "${group}"`,
      `makes "${group}" with two members`, { result: () => 'done' })
    const id = JSON.parse(out.trim().split('\n')[0]).usergroup
    await demo.shell(owner,
      `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e 'initEverything("everything"); ` +
      `$DB->setNodeParam($DB->getNodeById(${id}, "force"), "usergroup_owner", $DB->getNode("${boss}", "user")->{node_id}); print "ok"'`,
      `puts ${boss} in charge of it`, { result: (o) => o.trim() })

    await loginAs(page, boss, 'blah')
    const saved = await page.request.post('/api/nodelets', { data: { nodelet_ids: [RECENT_NODES] } })
    expect((await saved.json()).success, 'Recent Nodes is in the sidebar').toBeTruthy()
    await page.goto('/title/tomato')
    await page.goto('/title/Drafts')
    const clear = page.locator('.recent-nodes__clear-btn')
    await expect(clear).toBeVisible({ timeout: 15000 })
    const search = page.getByPlaceholder('Search drafts...')
    await expect(search).toBeVisible({ timeout: 15000 })

    await demo.note(owner, 'The connection goes', 'requests to the server get no answer')
    await page.route('**/api/**', (route) => route.abort())
    await demo.step(page, 'clears their recent nodes')
    await demo.click(clear)
    const notCleared = page.getByRole('alert').filter({ hasText: 'Your tracks were not cleared' })
    await expect(notCleared).toBeVisible({ timeout: 10000 })
    await expect(page.locator('.recent-nodes__list li').first(), 'the list is still there').toBeVisible()
    await demo.show(notCleared)

    await demo.step(page, 'searches their drafts')
    await search.fill('tea')
    const notSearched = page.getByRole('alert').filter({ hasText: 'The search did not work' })
    await expect(notSearched).toBeVisible({ timeout: 10000 })
    await demo.show(notSearched)
    await page.unroute('**/api/**')

    await demo.note(owner, 'The connection is back', '')
    await page.goto(`/node/${id}`)
    await demo.step(page, `opens ${group} and clicks Manage`)
    await demo.click(page.getByRole('button', { name: 'Manage' }))
    const modal = page.locator('.usergroup-editor__modal')
    const row = modal.locator('[draggable="true"]', { hasText: ann })
    await expect(row).toBeVisible({ timeout: 10000 })

    await demo.step(page, `clicks the × next to ${ann}`)
    await demo.click(row.getByTitle('Remove member'))
    const ask = page.getByRole('dialog', { name: 'Remove Member' })
    await expect(ask).toContainText(`Remove ${ann} from ${group}?`, { timeout: 10000 })
    await demo.show(ask)
    await demo.step(page, 'changes their mind')
    await demo.click(ask.getByRole('button', { name: 'Cancel' }))
    await expect(row, 'they are still a member').toBeVisible()

    await demo.step(page, 'clicks it again, and says yes')
    await demo.click(row.getByTitle('Remove member'))
    await demo.click(ask.getByRole('button', { name: 'Remove' }))
    await expect(row).toHaveCount(0, { timeout: 10000 })
    const done = modal.getByText(`Removed ${ann}`)
    await expect(done).toBeVisible()
    await demo.show(done)
  }, { cleanup })
})
