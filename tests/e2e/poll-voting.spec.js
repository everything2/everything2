const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member votes in a poll: they pick an option, the results replace the ballot with their
 * vote counted, and the poll still shows it after a reload.
 *
 * User: normaluser14 (pw "blah"; no other spec uses them). The harness plants an open poll
 * with two earlier votes and removes it afterwards.
 * Watch: `./tools/e2e-demo.sh poll-voting`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a member votes in a poll', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const member = await demo.actor(browser, 'normaluser14 (a member)', '#2f6f8f')
  const { page } = member
  const title = `Poll check ${Date.now()}`
  let pollId = 0

  const cleanup = async () => {
    if (!pollId) return
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); $DB->sqlDelete("pollvote", "pollvote_id=${pollId}"); ` +
      `my $n = $DB->getNodeById(${pollId}, "force"); $DB->nukeNode($n, -1, 1, 1) if $n; print "removed poll ${pollId}"'`,
      'removes the poll', { result: (o) => o.trim() })
  }

  await demo.scenario('poll-voting', [member], async () => {
    // Two earlier votes (root and genericdev) so the tally starts at 2.
    const out = await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $r = $DB->getNode("root", "user"); ` +
      `my $id = $DB->insertNode("${title}", "e2poll", $r, { question => "Tea or coffee?", doctext => "Tea\\nCoffee\\nNeither", ` +
      `poll_status => "open", poll_author => $r->{node_id}, e2poll_results => "1,1,0", totalvotes => 2, multiple => 0 }, 1); ` +
      `$DB->sqlInsert("pollvote", { pollvote_id => $id, voter_user => $r->{node_id}, choice => 0 }); ` +
      `$DB->sqlInsert("pollvote", { pollvote_id => $id, voter_user => $DB->getNode("genericdev", "user")->{node_id}, choice => 1 }); ` +
      `print "poll=$id"'`,
      'plants an open poll with 2 votes', { result: (o) => o.trim() })
    pollId = Number((out.match(/poll=(\d+)/) || [])[1] || 0)
    expect(pollId).toBeGreaterThan(0)

    await loginAs(page, 'normaluser14', 'blah')
    await page.goto('/') // warm worker

    await demo.step(page, 'opens the poll')
    await page.goto(`/node/${pollId}`)
    const option = page.locator('.poll-display__option', { hasText: 'Coffee' }).locator('.poll-display__radio')
    await expect(option).toBeVisible({ timeout: 10000 })
    const author = page.locator('.poll-display__author')
    await expect(author, 'nothing follows the author (#4846)').toHaveText('by root')
    await demo.show(author)

    await demo.step(page, 'picks Coffee and votes')
    await option.check()
    const voted = page.waitForResponse((r) => /\/api\/poll\/vote/.test(r.url()), { timeout: 10000 })
    await demo.click(page.locator('.poll-display__vote-btn'))
    const body = await (await voted).json()
    expect(body.success, JSON.stringify(body)).toBeTruthy()

    const total = page.locator('.poll-display__total-row .poll-display__total-cell--right').first()
    await expect(total, 'the results count their vote').toHaveText('3', { timeout: 10000 })
    const coffee = page.locator('.poll-display__result-row', { hasText: 'Coffee' }).locator('.poll-display__result-cell--votes')
    await expect(coffee, 'Coffee has 2 votes').toHaveText('2')
    const loose = await page.locator('.poll-display').evaluate((el) =>
      [...el.childNodes].filter((n) => n.nodeType === Node.TEXT_NODE).map((n) => n.textContent).join(''))
    expect(loose, 'nothing follows the results (#4846)').toBe('')
    await demo.show(page.locator('.poll-display__results-table'))

    await demo.step(page, 'reloads the poll')
    await page.reload()
    await expect(total, 'the poll still shows 3 votes').toHaveText('3', { timeout: 10000 })
    await expect(page.locator('.poll-display__vote-btn'), 'and no ballot, since they have voted').toHaveCount(0)
    await demo.show(page.locator('.poll-display__results-table'))
  }, { cleanup })
})
