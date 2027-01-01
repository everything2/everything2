const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The Publish dialog suggests e2nodes while the title is typed.
 *
 * A member publishes a draft into an e2node that's there already: they type the start of its title,
 * pick it from the list, and the writeup is in it. The dialog covers the rest: Enter closes the list
 * before it publishes.
 *
 * User: a throwaway e2e_tmp_* member (tools/e2e-member.pl, pw "blah"), removed with all they wrote.
 * Watch: `./tools/e2e-demo.sh publish-title-suggestions` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e`

test('the publish dialog suggests e2nodes, and publishes into the one picked', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = member
  const n = Date.now() % 1e6
  const name = `e2e_tmp_sug${n}`
  const start = `Teapots of ${n}`
  const titles = [`${start} and their lids`, `${start} worth keeping`]
  let e2nodes = []

  const cleanup = async () => {
    await demo.shell(member, `${MEMBER_TOOL} remove ${name}`,
      'removes the test member and everything they wrote', { result: (o) => o.trim() })
    // The e2nodes belong to nobody, so they go separately
    if (e2nodes.length) {
      await demo.shell(member, `${PERL} 'initEverything("everything"); for (${e2nodes.join(',')}) { my $e = $DB->getNodeById($_) or next; $DB->nukeNode($e, -1, 1, 1) } print "removed"'`,
        'removes the two e2nodes', { result: (o) => o.trim() })
    }
  }

  await demo.scenario('publish-title-suggestions', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a member', { result: () => name })
    await demo.shell(member, `${PERL} 'initEverything("everything"); print join ",", map { $DB->insertNode($_, "e2node", -1, {}) } ${titles.map((title) => `"${title}"`).join(', ')}'`,
      'makes two e2nodes', { result: (o) => { e2nodes = o.trim().split(','); return titles.join(' · ') } })
    expect(e2nodes.every((id) => /^\d+$/.test(id)), `the e2nodes: ${e2nodes}`).toBe(true)
    await loginAs(page, name, 'blah')

    const made = await (await page.request.post('/api/drafts', { data: { title: 'untitled', doctext: '<p>The brown one pours without a drip.</p>' } })).json()
    const id = made.draft && made.draft.node_id
    expect(id, 'a draft').toBeTruthy()
    await page.goto(`/node/${id}`)

    await demo.step(page, 'clicks Publish and types the start of a title')
    await demo.click(page.getByTitle('Publish this draft'))
    const title = page.locator('.publish-modal-input')
    await expect(page.locator('.publish-modal-suggestions'), 'nothing is suggested before they type').toHaveCount(0)
    await title.fill('')
    await title.pressSequentially(start, { delay: demo.DEMO ? 70 : 0 })
    const list = page.locator('.publish-modal-suggestions')
    await expect(list.locator('.publish-modal-suggestion')).toHaveText(titles, { timeout: 10000 })
    await demo.show(list)

    await demo.step(page, 'picks the second one')
    await demo.click(list.getByText(titles[1]))
    await expect(title).toHaveValue(titles[1])
    await expect(list).toHaveCount(0)
    await demo.show(title)

    await demo.step(page, 'publishes')
    await expect(page.locator('.publish-modal-select'), 'the types have loaded').not.toHaveValue('', { timeout: 10000 })
    await demo.click(page.locator('.publish-modal-submit-btn'))
    await page.waitForURL((url) => url.pathname.startsWith('/title/'), { timeout: 15000 })
    await expect(page.locator('h1').filter({ hasText: titles[1] })).toBeVisible({ timeout: 15000 })
    const writeup = page.locator(`article#writeup_${id}`)
    await expect(writeup, 'the writeup is in that e2node').toContainText('pours without a drip', { timeout: 15000 })
    await demo.show(writeup)
  }, { cleanup })
})
