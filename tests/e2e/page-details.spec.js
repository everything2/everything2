const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Three small things on pages people use:
 *   - the "edit" button in Everything Poll Directory can be read, like the ones beside it (#4800);
 *   - a document has one line under its title, not two (#4577);
 *   - Decloaker's "Back into the shadows" shows in Other Users straight away, without a reload.
 *
 * Users: e2e_admin (pw "test123"), who only looks; a throwaway e2e_tmp_* member who can cloak
 * (tools/e2e-member.pl, pw "blah"), removed after along with a poll and a document.
 * Watch: `./tools/e2e-demo.sh page-details`. Desktop, for the sidebar.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const OTHER_USERS = 91

test('poll buttons, documents and Decloaker look right', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const visitor = await demo.actor(browser, 'an admin, then a member', '#38495e', { device: 'desktop' })
  const { page } = visitor
  const n = Date.now() % 1e6
  const name = `e2e_tmp_clk${n}`
  let doc

  const cleanup = () => demo.shell(visitor,
    (doc ? `${PERL} 'initEverything("everything"); $DB->nukeNode($DB->getNodeById(${doc}, "force"), -1, 1, 1)' && ` : '') +
    `${MEMBER_TOOL} remove ${name}`,
    'removes the document and the member', { result: (o) => o.trim() })

  await demo.scenario('page-details', [visitor], async () => {
    const out = await demo.shell(visitor,
      `${MEMBER_TOOL} create ${name} --level 12 --xp 60000 && ${PERL} 'initEverything("everything"); ` +
      `print $DB->insertNode("House rules ${n}", "document", $DB->getNode("root", "user"), { doctext => "<p>Be kind, and cite your sources.</p>" }, 1)'`,
      'makes a member who can cloak, and a document', { result: () => 'done' })
    doc = out.trim().split('\n').pop()

    await demo.step(page, 'an admin opens Everything Poll Directory')
    await loginAs(page, 'e2e_admin', 'test123')
    await page.goto('/title/Everything%20Poll%20Directory')
    const actions = page.locator('.poll-directory__admin-actions').first()
    const colour = (locator) => locator.evaluate((el) => getComputedStyle(el).color)
    await expect(actions.getByRole('link', { name: 'edit' })).toBeVisible({ timeout: 10000 })
    expect(await colour(actions.getByRole('link', { name: 'edit' })), '"edit" has the same text colour as "delete"')
      .toBe(await colour(actions.getByRole('button', { name: 'delete' })))
    await demo.show(actions, 2500)

    await demo.step(page, 'opens a document')
    await page.goto(`/node/${doc}`)
    const content = page.locator('.document-page .content')
    await expect(content).toContainText('Be kind', { timeout: 10000 })
    expect(await content.evaluate((el) => getComputedStyle(el).borderTopWidth), 'no second line under the title').toBe('0px')
    await demo.show(content, 2500)

    await demo.step(page, `signs in as ${name} and opens Decloaker`)
    await page.context().clearCookies()
    await page.goto('/')
    await loginAs(page, name, 'blah')
    await page.request.post('/api/nodelets', { data: { nodelet_ids: [OTHER_USERS] } })
    await page.goto('/title/Decloaker')
    const back = page.getByRole('button', { name: 'Back into the shadows' })
    await expect(back).toBeVisible({ timeout: 10000 })
    const me = page.locator('#other_users li', { hasText: name })
    await expect(me, 'they are in Other Users, for all to see').toBeVisible({ timeout: 10000 })
    const cloaked = page.getByRole('checkbox', { name: 'Cloaked' })
    await expect(cloaked).not.toBeChecked()
    await demo.show(me)
    await demo.step(page, 'clicks "Back into the shadows"')
    await demo.click(back)
    await expect(cloaked, 'Other Users says so at once').toBeChecked({ timeout: 10000 })
    await expect(me, '... and no longer lists them').toHaveCount(0)
    await demo.show(cloaked, 2500)
  }, { cleanup })
})
