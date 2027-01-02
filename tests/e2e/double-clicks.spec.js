const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A double click does what one click does (#5230).
 *
 * A member removes one of their personal links with a double click, and the next one is still there; then votes
 * the same way, and isn't told that it failed. Requests are held for half a second and answered one after the other,
 * so that both clicks come before an answer, and a second request would find what the first one did.
 *
 * Users: two throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed after with all they wrote.
 * Watch: `./tools/e2e-demo.sh double-clicks`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERSONAL_LINKS = 174581

test('a double click removes one link, and casts one vote', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'a member', '#2f6f8f', { device: 'desktop' })
  const { page } = member
  const n = Date.now() % 1e6
  const names = [`e2e_tmp_dcm${n}`, `e2e_tmp_dcw${n}`]
  let writeup

  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${names.join(' ')}`,
    'removes both members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('double-clicks', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${names[0]} --level 5 --xp 2000`, 'makes a member who can vote', { result: () => names[0] })
    await demo.shell(member, `${MEMBER_TOOL} create ${names[1]} --writeup`, 'and another, with a writeup',
      { result: (o) => { writeup = JSON.parse(o.trim().split('\n').pop()); return names[1] } })
    await demo.shell(member, `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e 'initEverything("everything"); my $u = $DB->getNode("${names[0]}", "user"); $u->{votesleft} = 5; $DB->updateNode($u, -1); print "5 votes"'`,
      'gives the first five votes', { result: (o) => o.trim() })
    await loginAs(page, names[0], 'blah')
    const saved = await page.request.post('/api/nodelets', { data: { nodelet_ids: [PERSONAL_LINKS] } })
    expect((await saved.json()).success, 'Personal Links is in the sidebar').toBeTruthy()
    await page.request.post('/api/personallinks/update', { data: { links: ['tea', 'coffee', 'cocoa'] } })
    await page.goto(`/node/${writeup.writeup}`)
    let before = Promise.resolve()
    const inTurn = (route) => {
      before = before.then(async () => {
        await new Promise((resolve) => setTimeout(resolve, 500))
        await route.fulfill({ response: await route.fetch() })
      })
      return before
    }
    await page.route('**/api/personallinks/delete/**', inTurn)
    await page.route('**/api/vote/**', inTurn)

    const links = page.locator('.personal-links__list')
    await expect(links.locator('li')).toHaveCount(3, { timeout: 10000 })
    await demo.show(links)
    await demo.step(page, 'double-clicks the [x] next to "tea"')
    await links.locator('.personal-links__delete').first().dblclick()
    await expect(links.locator('li')).toHaveText([/^coffee/, /^cocoa/], { timeout: 10000 })
    await page.waitForTimeout(2500) // long enough for a second answer
    await expect(links.locator('li'), 'only that one went').toHaveText([/^coffee/, /^cocoa/])
    await demo.show(links)

    await demo.step(page, 'double-clicks Upvote')
    const up = page.getByTitle('Upvote').first()
    await up.dblclick()
    await expect(up).toBeDisabled({ timeout: 10000 })
    await page.waitForTimeout(2500)
    // Looked at once: the message goes away by itself after five seconds
    expect(await page.getByText(/Failed to cast vote/).count(), 'it is not said to have failed').toBe(0)
    await demo.show(up)
  }, { cleanup })
})
