const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An admin clears spam accounts with The Old Hooked Pole.
 *
 * The admin pastes a list of usernames and clicks "Get The Hook!". An account that never logged
 * in and wrote nothing is deleted; one that has logged in is locked instead; a name with no
 * account is skipped. The page reports each outcome.
 *
 * User: e2e_admin (pw "test123"). The harness makes the two throwaway spam accounts and removes
 * whatever is left of them afterwards.
 * Watch: `./tools/e2e-demo.sh hooked-pole`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an admin clears spam accounts with The Old Hooked Pole', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin (an admin)', '#38495e')
  const { page } = admin
  const word = `${Date.now() % 1e9}` // digits: soundex ignores them, so the titles always fit
  const never = `spam_${word}_new`
  const seen = `spam_${word}_seen`
  const nobody = `spam_${word}_nobody`

  const cleanup = async () => {
    await demo.shell(admin,
      `${PERL} 'initEverything("everything"); for my $t ("${never}", "${seen}") { ` +
      `my $u = $DB->getNode($t, "user") or next; $DB->nukeNode($u, -1, 0, 1); $DB->sqlDelete("user", "user_id=$u->{node_id}") } print "removed"'`,
      'removes whatever is left of the throwaway accounts', { result: (out) => out.trim() })
  }

  await demo.scenario('hooked-pole', [admin], async () => {
    await demo.shell(admin,
      `${PERL} 'initEverything("everything"); my $type = $DB->getType("user"); my $root = $DB->getNode("root", "user"); ` +
      `for (["${never}", undef], ["${seen}", "2026-01-01 12:00:00"]) { my $id = $DB->insertNode($_->[0], $type, $root, undef, 1); ` +
      `$DB->sqlDelete("user", "user_id=$id"); $DB->sqlInsert("user", { user_id => $id, acctlock => 0, ($_->[1] ? (lasttime => $_->[1]) : ()) }); ` +
      `print "$_->[0] " }'`,
      'makes two throwaway spam accounts: one never logged in, one that has',
      { result: (out) => out.trim() })

    await loginAs(page, 'e2e_admin', 'test123')
    await page.goto('/') // warm worker, the way admins arrive

    await demo.step(page, 'opens The Old Hooked Pole and lists the accounts')
    await page.goto('/title/The%20Old%20Hooked%20Pole')
    await page.locator('.hooked-pole__textarea').fill([never, seen, nobody].join('\n'))

    await demo.step(page, 'clicks "Get The Hook!"')
    await demo.click(page.getByRole('button', { name: /Get The Hook/ }))
    const results = page.locator('.hooked-pole__results-list')
    await expect(results.locator('.hooked-pole__result-item'), 'each account gets an outcome').toHaveCount(3, { timeout: 15000 })
    await expect(results.locator('.hooked-pole__result-item', { hasText: never }), 'the never-used account is deleted')
      .toHaveClass(/--deleted/)
    await expect(results.locator('.hooked-pole__result-item', { hasText: seen }), 'the one that logged in is locked')
      .toHaveClass(/--locked/)
    await expect(results.locator('.hooked-pole__result-item', { hasText: nobody }), 'and the unknown name is skipped')
      .toHaveClass(/--skipped/)
    await demo.show(results)
  }, { cleanup })
})
