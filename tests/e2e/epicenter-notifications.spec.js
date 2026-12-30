const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * What the Epicenter says about a member's balances.
 *
 * It lists the votes and C!s they have left today. When their GP or XP has gone up since the last
 * page it says by how much, once: the next page doesn't repeat it. When a balance has gone down it
 * says nothing. A member who opted out of GP hears about XP but not GP.
 *
 * (Real votes and a real GP grant: vote-rewards.spec.js and gp-transfer.spec.js.)
 *
 * User: normaluser25 (pw "blah"); no other spec changes its balances. The harness changes them
 * and puts them back after. Desktop only: phones have no Epicenter.
 */
test.setTimeout(demo.DEMO ? 180000 : 120000)

const MEMBER = 'normaluser25'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('the Epicenter reports gains once, and never a loss', async ({ browser }) => {
  const member = await demo.actor(browser, MEMBER, '#38495e')
  const { page } = member
  const epicenter = page.locator('#epicenter')
  const xp = epicenter.locator('#experience')
  const gp = epicenter.locator('#gp')
  let before

  // $u is the member as a node, $v their settings
  const perl = (code, what) => demo.shell(member,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user", "force"); my $v = Everything::Settings->of($u); ${code}'`,
    what, { result: (o) => o.trim() })
  const change = (balances, what) => perl(
    `${Object.entries(balances).map(([field, by]) => `$u->{${field}} += ${by};`).join(' ')} $DB->updateNode($u, -1); print "done"`, what)
  const visit = async () => {
    await page.goto('/title/Settings')
    await expect(epicenter).toBeVisible({ timeout: 10000 })
  }

  const cleanup = async () => {
    if (!before) return
    const [GP, experience, votesleft, cools, optout] = before
    await perl(`@$u{qw(GP experience votesleft)} = (${GP}, ${experience}, ${votesleft}); $DB->updateNode($u, -1); ` +
      `$v = Everything::Settings->of($u); $v->{cools} = ${cools}; ${optout === '1' ? '$v->{GPoptout} = 1' : 'delete $v->{GPoptout}'}; ` +
      `delete @$v{qw(oldGP oldexp)}; Everything::Settings->save($u, $v); print "put back"`, 'puts the balances back')
  }

  await demo.scenario('epicenter-notifications', [member], async () => {
    // Signing in first: the first visit of the day tops up votes
    await loginAs(page, MEMBER, 'blah')
    const out = await perl('print "had=", join(":", (map { int($u->{$_} || 0) } qw(GP experience votesleft)), int($v->{cools} || 0), $v->{GPoptout} ? 1 : 0)', 'notes the balances')
    before = out.match(/had=(\S+)/)[1].split(':')

    await perl('@$u{qw(GP experience votesleft)} = (500, 500, 7); $DB->updateNode($u, -1); $v->{cools} = 2; delete $v->{GPoptout}; Everything::Settings->save($u, $v); print "done"',
      'gives them 500 GP, 500 XP, 7 votes and 2 C!s')
    await visit() // from here on the site remembers 500 of each
    await visit()

    await demo.step(page, 'votes and C!s left today')
    await expect(epicenter.locator('#voteschingsleft')).toHaveText('You have 2 C!s and 7 votes left today.')
    await expect(xp).toHaveCount(0)
    await expect(gp).toHaveCount(0)
    await demo.show(epicenter)

    await change({ GP: 20, experience: 50 }, 'they earn 20 GP and 50 XP')
    await demo.step(page, 'opens a page after earning GP and XP')
    await visit()
    await expect(gp).toHaveText('Yay! You gained 20 GP!')
    await expect(xp).toContainText('50 experience points')
    await demo.show(epicenter)

    await demo.step(page, 'opens another page: it is not said twice')
    await visit()
    await expect(gp).toHaveCount(0)
    await expect(xp).toHaveCount(0)

    await change({ GP: -100, experience: -100 }, 'they lose 100 of each')
    await demo.step(page, 'after losing some, nothing is said')
    await visit()
    await expect(gp).toHaveCount(0)
    await expect(xp).toHaveCount(0)

    await change({ GP: 1, experience: 1 }, 'they earn 1 of each')
    await demo.step(page, 'the next gain counts from the lower balance')
    await visit()
    await expect(gp).toHaveText('Yay! You gained 1 GP.')
    await expect(xp).toContainText('1 experience point!')
    await demo.show(epicenter)

    await perl('$v->{GPoptout} = 1; Everything::Settings->save($u, $v); print "done"', 'they opt out of GP')
    await change({ GP: 5, experience: 5 }, 'their balances go up again')
    await demo.step(page, 'opted out of GP: only the XP is mentioned')
    await visit()
    await expect(xp).toContainText('5 experience points')
    await expect(gp).toHaveCount(0)
  }, { cleanup })
})
