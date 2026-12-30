const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member uses an easter egg in the chatterbox.
 *
 * normaluser30 (pw "blah") has two easter eggs. They type "/hug root" in the chatterbox; the hug
 * shows in chatter, and the Gift Shop then shows one egg left.
 *
 * User: normaluser30; no other spec uses them. The harness sets their eggs and clears their earlier
 * public chatter before, and clears the eggs after.
 * Watch: `./tools/e2e-demo.sh egg-commands`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const setEggs = (n) =>
  `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser30", "user"); ` +
  `Everything::Settings->save($u, { easter_eggs => ${n} }); print "eggs: ${n}"'`
// Chat skips a line the same user said in the last few minutes, so start from a clean slate.
const clearChatter =
  `${PERL} 'initEverything("everything"); my $u = $DB->getNode("normaluser30", "user"); ` +
  `my $n = $DB->sqlDelete("message", "for_user=0 AND author_user=" . $u->{node_id}); print "removed: " . ($n + 0)'`

test('a member uses an easter egg in the chatterbox', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const member = await demo.actor(browser, 'normaluser30 (a member)', '#38495e')
  const { page } = member

  await demo.scenario('egg-commands', [member], async () => {
    await demo.shell(member, setEggs(2), 'gives normaluser30 two easter eggs', { result: (out) => out.trim() })
    await demo.shell(member, clearChatter, 'clears normaluser30\'s earlier public chatter', { result: (out) => out.trim() })
    await loginAs(page, 'normaluser30', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'types "/hug root" in the chatterbox')
    const chatterbox = page.locator('#chatterbox')
    await chatterbox.waitFor({ state: 'visible', timeout: 10000 })
    const hugs = page.locator('#chatterbox_chatter em', { hasText: 'normaluser30 hugs root' })
    await expect(hugs, 'no earlier hug in chat').toHaveCount(0)
    await page.fill('#message', '/hug root')
    await demo.click(page.locator('#message_send'))
    const hug = hugs.last()
    await expect(hug, 'the hug shows in chatter').toBeVisible({ timeout: 10000 })
    await demo.show(hug)

    await demo.step(page, 'opens the Gift Shop')
    await page.goto('/title/E2%20Gift%20Shop')
    const holdings = page.locator('p, div', { hasText: /You currently have/ }).last()
    await expect(holdings, 'one egg is left').toContainText(/\b1 easter egg\b/, { timeout: 10000 })
    await demo.show(holdings)
  }, {
    cleanup: async () => {
      await demo.shell(member, setEggs(0), 'clears normaluser30\'s eggs', { result: (out) => out.trim() })
    },
  })
})
