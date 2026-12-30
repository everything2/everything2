const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member shops at the E2 Gift Shop: buys votes and an easter egg, then gives a friend some votes
 * and their only egg.
 *
 * The member types a number of votes and clicks Buy Votes, then clicks Buy Easter Egg. Each
 * purchase confirms on the page ("1 egg", not "1 eggs"), and after a reload the egg is still
 * counted. They give 2 votes to a friend, who finds Cool Man Eddie's message about it in their
 * Message Inbox. Then they give the friend their one egg: the confirmation stays on screen as Give
 * Eggs switches to "you don't have any eggs" (#4867).
 *
 * Users: normaluser18 (the member) and normaluser21 (the friend), both pw "blah"; no other spec uses
 * them. The harness raises the member to a level that can buy eggs and give votes, with GP to spend,
 * and puts both users' balances back after.
 * Watch: `./tools/e2e-demo.sh gift-shop`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const USER = 'normaluser18'
const FRIEND = 'normaluser21'

test('a member buys votes and an easter egg at the Gift Shop, and gives a friend votes', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const member = await demo.actor(browser, `${USER} (a member)`, '#38495e')
  const friend = await demo.actor(browser, `${FRIEND} (their friend)`, '#2f6f8f')
  const { page } = member
  let saved

  const cleanup = async () => {
    if (!saved) return
    const [exp, gp, votes, friendVotes, friendSanctity, friendEggs, lastMessage] = saved
    await demo.shell([member, friend],
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); ` +
      `@$u{qw(experience GP votesleft)} = (${exp}, ${gp}, ${votes}); $DB->updateNode($u, -1); ` +
      `my $v = Everything::Settings->of($u); delete @$v{qw(numwriteups easter_eggs easter_eggs_bought)}; Everything::Settings->save($u, $v); ` +
      `my $f = $DB->getNode("${FRIEND}", "user"); @$f{qw(votesleft sanctity)} = (${friendVotes}, ${friendSanctity}); $DB->updateNode($f, -1); ` +
      `my $fv = Everything::Settings->of($f); if (${friendEggs}) { $fv->{easter_eggs} = ${friendEggs} } else { delete $fv->{easter_eggs} } Everything::Settings->save($f, $fv); ` +
      `$DB->sqlDelete("message", "for_user=$f->{node_id} AND message_id > ${lastMessage}"); ` +
      `print "restored"'`,
      'puts both users\' balances back and removes the message', { result: (o) => o.trim() })
  }

  await demo.scenario('gift-shop', [member, friend], async () => {
    // Sign in first: the first visit of the day tops up votes, which would replace the harness's 10
    await Promise.all([loginAs(page, USER, 'blah'), loginAs(friend.page, FRIEND, 'blah')])
    await Promise.all([page.goto('/'), friend.page.goto('/')]) // warm workers, the way members arrive
    const out = await demo.shell([member, friend],
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); ` +
      `my $f = $DB->getNode("${FRIEND}", "user"); ` +
      `print "was=", join(",", @$u{qw(experience GP votesleft)}, map({ $_ || 0 } @$f{qw(votesleft sanctity)}), Everything::Settings->of($f)->{easter_eggs} || 0, $DB->sqlSelect("MAX(message_id)", "message") || 0), " "; ` +
      `@$u{qw(experience GP votesleft)} = (50000, 500, 10); $DB->updateNode($u, -1); ` +
      `my $v = Everything::Settings->of($u); $v->{numwriteups} = 100; delete $v->{easter_eggs}; Everything::Settings->save($u, $v); ` +
      `print "now level ", $APP->get_blessed_node($DB->getNode("${USER}", "user"))->level, " with 500 GP"'`,
      `raises ${USER} to a high level with 500 GP`, { result: (o) => o.replace(/was=\S+ /, '').trim() })
    const was = /was=(-?\d+),(-?\d+),(-?\d+),(-?\d+),(-?\d+),(\d+),(\d+)/.exec(out)
    expect(was, 'the harness read the starting values').toBeTruthy()
    saved = was.slice(1).map(Number)

    await page.goto('/title/E2%20Gift%20Shop')

    await demo.step(page, 'buys 3 votes')
    const votes = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'The Gift of Votes' }) })
    await votes.locator('input[type="number"]').fill('3', { timeout: 10000 })
    await demo.click(votes.getByRole('button', { name: 'Buy Votes' }))
    const bought = votes.locator('.giftshop-success')
    await expect(bought, 'the votes are bought').toContainText('You purchased 3 votes. You now have 13 votes in total.', { timeout: 10000 })
    await demo.show(bought)

    await demo.step(page, 'buys an easter egg')
    const eggs = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'The Gift of Eggs' }) })
    await demo.click(eggs.getByRole('button', { name: 'Buy Easter Egg', exact: true }))
    const egg = eggs.locator('.giftshop-success')
    await expect(egg, 'the egg is bought').toContainText('You purchased 1 easter egg. You now have 1 egg.', { timeout: 10000 })
    await demo.show(egg)

    await demo.step(page, 'reloads the page')
    await page.reload()
    const holdings = page.locator('p, div', { hasText: /You currently have/ }).last()
    await expect(holdings, 'the egg is still counted').toContainText(/\b1 easter egg\b/, { timeout: 10000 })
    await demo.show(holdings)

    await demo.step(page, `gives 2 votes to ${FRIEND}`)
    const give = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'Give Votes', exact: true }) })
    await give.getByPlaceholder('username').fill(FRIEND, { timeout: 10000 })
    await give.locator('input[type="number"]').fill('2')
    await demo.click(give.getByRole('button', { name: 'Give Votes!' }))
    const given = give.locator('.giftshop-success')
    await expect(given, 'the votes are given').toContainText(`2 votes given to ${FRIEND}`, { timeout: 10000 })
    await expect(give, 'and taken from the 13 they had').toContainText('You currently have 11 votes')
    await demo.show(give)

    await demo.step(friend.page, 'opens their Message Inbox')
    await friend.page.goto('/title/Message%20Inbox')
    const note = friend.page.locator('#mainbody').getByText(/gave you.*2 votes to spend/).first()
    await expect(note, 'Cool Man Eddie tells them about the gift').toBeVisible({ timeout: 15000 })
    await demo.show(note)

    await demo.step(page, `gives their only egg to ${FRIEND}`)
    const giveEgg = page.locator('.giftshop-section', { has: page.getByRole('heading', { name: 'Give Eggs', exact: true }) })
    await giveEgg.getByPlaceholder('username').fill(FRIEND, { timeout: 10000 })
    await demo.click(giveEgg.getByRole('button', { name: 'Egg them!' }))
    const eggGiven = giveEgg.locator('.giftshop-success')
    await expect(eggGiven, 'the confirmation stays on screen').toContainText(`An easter egg has been given to ${FRIEND}.`, { timeout: 10000 })
    await expect(giveEgg, 'as the section says there are none left').toContainText("you don't have any eggs to give away")
    await demo.show(giveEgg)
  }, { cleanup })
})
