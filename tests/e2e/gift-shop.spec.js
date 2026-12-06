const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member shops at the E2 Gift Shop: buys votes, then an easter egg.
 *
 * The member types a number of votes and clicks Buy Votes, then clicks Buy Easter Egg. Each
 * purchase confirms on the page, and after a reload the egg is still counted.
 *
 * User: normaluser18 (pw "blah"); no other spec uses them. The harness raises them to a level that
 * can buy eggs with GP to spend, and puts their level, GP, votes and eggs back after.
 * Watch: `./tools/e2e-demo.sh gift-shop`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const USER = 'normaluser18'

test('a member buys votes and an easter egg at the Gift Shop', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, `${USER} (a member)`, '#38495e')
  const { page } = member
  let saved

  const cleanup = async () => {
    if (!saved) return
    const [exp, gp, votes] = saved
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); ` +
      `@$u{qw(experience GP votesleft)} = (${exp}, ${gp}, ${votes}); $DB->updateNode($u, -1); ` +
      `my $v = $APP->getVars($u); delete @$v{qw(numwriteups easter_eggs easter_eggs_bought)}; Everything::setVars($u, $v); ` +
      `print "restored"'`,
      `puts ${USER}'s level, GP, votes and eggs back`, { result: (o) => o.trim() })
  }

  await demo.scenario('gift-shop', [member], async () => {
    const out = await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); ` +
      `print "was=$u->{experience},$u->{GP},$u->{votesleft} "; ` +
      `@$u{qw(experience GP votesleft)} = (50000, 500, 10); $DB->updateNode($u, -1); ` +
      `my $v = $APP->getVars($u); $v->{numwriteups} = 100; delete $v->{easter_eggs}; Everything::setVars($u, $v); ` +
      `print "now level ", $APP->getLevel($DB->getNode("${USER}", "user")), " with 500 GP"'`,
      `raises ${USER} to a high level with 500 GP`, { result: (o) => o.replace(/was=\S+ /, '').trim() })
    const was = /was=(-?\d+),(-?\d+),(-?\d+)/.exec(out)
    expect(was, 'the harness read the starting values').toBeTruthy()
    saved = was.slice(1).map(Number)

    await loginAs(page, USER, 'blah')
    await page.goto('/') // warm worker, the way members arrive
    await page.goto('/title/E2%20Gift%20Shop')

    await demo.step(page, 'buys 3 votes')
    const votes = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'The Gift of Votes' }) })
    await votes.locator('input[type="number"]').fill('3', { timeout: 10000 })
    await demo.click(votes.getByRole('button', { name: 'Buy Votes' }))
    const bought = votes.locator('.giftshop-success')
    await expect(bought, 'the votes are bought').toContainText('You purchased 3 votes. You now have 13 total votes.', { timeout: 10000 })
    await demo.show(bought)

    await demo.step(page, 'buys an easter egg')
    const eggs = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'The Gift of Eggs' }) })
    await demo.click(eggs.getByRole('button', { name: 'Buy Easter Egg', exact: true }))
    const egg = eggs.locator('.giftshop-success')
    await expect(egg, 'the egg is bought').toContainText('You purchased 1 easter egg. You now have 1 eggs.', { timeout: 10000 })
    await demo.show(egg)

    await demo.step(page, 'reloads the page')
    await page.reload()
    const holdings = page.locator('p, div', { hasText: /You currently have/ }).last()
    await expect(holdings, 'the egg is still counted').toContainText(/\b1 easter egg\b/, { timeout: 10000 })
    await demo.show(holdings)
  }, { cleanup })
})
