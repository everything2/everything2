const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Small page fixes (#4873), as a member meets them:
 *   - Old Writeup Settings opens on Settings' Advanced tab (it was blank below the tabs);
 *   - Online Only /msg says whether the member's option is on, and links to Settings;
 *   - an empty E2 Penny Jar can be refilled with Give;
 *   - Everything's Most Wanted takes an outlaw title with "&" and a quote;
 *   - Message Outbox shows the Inbox and Sent counts on their own tabs;
 *   - a new member opens Decloaker: they're uncloaked, with no "Back into the shadows" button.
 *
 * The harness makes a Level 2+ member with GP and a new member, an e2node to post a bounty on,
 * and empties the penny jar; afterwards it puts the jar back and deletes all of it.
 * The Blind Voting Booth's vote-count fix and Display Categories' paging are covered by jest and
 * t/285 (a booth vote would change a random writeup's reputation).
 */
test.setTimeout(demo.DEMO ? 240000 : 90000)

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/everything/t/lib -I/var/libraries/lib/perl5 -MEverything -e'

test('a member uses the fixed pages', async ({ browser }) => {
  const visitor = await demo.actor(browser, 'a member, then a new member', '#38495e')
  const { page } = visitor
  const stamp = Date.now().toString(36)
  const member = `e2efix-${stamp}`
  const newbie = `e2efixnew-${stamp}`
  const outlaw = `Salt & Pepper's "Best" ${stamp}`
  // The same title as a Perl string, with no quote characters to trip the shell.
  const outlawPerl = `"Salt & Pepper\\x27s \\x22Best\\x22 ${stamp}"`
  let jar = null

  const cleanup = async () => {
    await demo.shell(visitor,
      `${PERL} 'initEverything("everything"); ` +
      (jar === null ? '' : `my $j = $DB->getNode("penny jar", "setting"); my $v = Everything::Settings->of($j); $v->{1} = ${jar}; Everything::Settings->save($j, $v); $DB->updateNode($j, -1); `) +
      `for my $s ("outlaws", "bounties", "bounty comments", "bounty order") { my $n = $DB->getNode($s, "setting") or next; my $v = Everything::Settings->of($n); ` +
      `my @k = grep { $_ eq "${member}" || ($v->{$_} // "") eq "${member}" } keys %$v; next unless @k; delete @$v{@k}; Everything::Settings->save($n, $v); $DB->updateNode($n, -1) } ` +
      `my $e = $DB->getNode(${outlawPerl}, "e2node"); $DB->nukeNode($e, -1, 0, 1) if $e; ` +
      `for my $t ("${member}", "${newbie}") { my $u = $DB->getNode($t, "user") or next; ` +
      `$DB->sqlDelete("message", "author_user=$u->{node_id} OR for_user=$u->{node_id}"); $DB->sqlDelete("room", "member_user=$u->{node_id}"); ` +
      `$DB->nukeNode($u, -1, 0, 1); $DB->sqlDelete("user", "user_id=$u->{node_id}") } print "put the jar back and removed the test users"'`,
      'puts the penny jar back and deletes the bounty, messages, e2node and test users', { result: (o) => o.trim() })
  }

  await demo.scenario('page-fixes', [visitor], async () => {
    jar = Number((await demo.shell(visitor,
      `${PERL} 'use TestSeed; initEverything("everything"); ` +
      `TestSeed::make_user($DB, $APP, title => "${member}", password => "blah", experience => 50000, numwriteups => 100, GP => 500); ` +
      `TestSeed::make_user($DB, $APP, title => "${newbie}", password => "blah"); ` +
      `$DB->insertNode(${outlawPerl}, "e2node", $DB->getNode("root", "user"), {}, 1); ` +
      `my $j = $DB->getNode("penny jar", "setting"); my $v = Everything::Settings->of($j); print int($v->{1} || 0); $v->{1} = 0; Everything::Settings->save($j, $v); $DB->updateNode($j, -1)'`,
      'makes a member and a new member, an e2node to post a bounty on, and empties the penny jar',
      { result: (o) => `the jar had ${o.trim()} pennies; now empty` })).trim())

    await demo.step(page, 'signs in as a member and opens Old Writeup Settings')
    await loginAs(page, member, 'blah')
    await page.goto('/title/Old%20Writeup%20Settings')
    const pageDisplay = page.getByRole('heading', { name: 'Page Display' })
    await expect(pageDisplay).toBeVisible({ timeout: 10000 })
    await demo.show(pageDisplay)

    await demo.step(page, 'opens Online Only /msg')
    await page.goto('/title/online%20only%20%2Fmsg')
    const status = page.locator('.online-only-msg__status')
    await expect(status).toContainText('currently have this option disabled', { timeout: 10000 })
    await expect(page.locator('a[href="/title/Settings#advanced"]')).toHaveText('Settings')
    await demo.show(status)

    await demo.step(page, 'opens the empty E2 Penny Jar and gives a penny')
    await page.goto('/title/E2%20Penny%20Jar')
    const count = page.locator('.penny-jar__count')
    await expect(count).toHaveText('There are no more pennies in the penny jar!', { timeout: 10000 })
    await expect(page.getByRole('button', { name: /Take!/ })).toBeDisabled()
    await demo.click(page.getByRole('button', { name: /Give!/ }))
    await expect(count).toHaveText('There is currently 1 penny in the penny jar.', { timeout: 10000 })
    await demo.show(count)

    await demo.step(page, `posts a bounty on "${outlaw}"`)
    await page.goto(`/title/${encodeURIComponent("Everything's Most Wanted")}`)
    await demo.click(page.getByRole('button', { name: /Add a Bounty/ }))
    await page.getByPlaceholder('Enter nodeshell title').fill(outlaw)
    await page.getByPlaceholder('0', { exact: true }).fill('0')
    await demo.click(page.getByRole('button', { name: /Post Bounty/ }))
    await expect(page.locator('.emw__message')).toContainText('Your bounty has been posted!', { timeout: 10000 })
    const row = page.locator('.emw__table tr', { hasText: member })
    await expect(row.getByRole('link', { name: outlaw, exact: true })).toBeVisible({ timeout: 10000 })
    await demo.show(row)

    await demo.step(page, `sends ${newbie} a message, then opens Message Outbox`)
    const sent = await page.evaluate(async (to) => {
      const r = await fetch('/api/messages/create', { method: 'POST', credentials: 'same-origin',
        headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ for: to, message: 'Welcome aboard!' }) })
      return r.json()
    }, newbie)
    expect(sent && !sent.error, JSON.stringify(sent)).toBeTruthy()
    await page.goto('/title/Message%20Outbox')
    const tabs = page.locator('.message-inbox-tab-count')
    await expect(tabs).toHaveText(['(0)', '(1)'], { timeout: 10000 })
    await demo.show(page.locator('.message-inbox-tab').first())

    await demo.step(page, `signs in as ${newbie} (a new member) and opens Decloaker`)
    await page.context().clearCookies()
    await page.goto('/')
    await loginAs(page, newbie, 'blah')
    await page.goto('/title/Decloaker')
    const said = page.getByText('...like a new-born babe....')
    await expect(said).toBeVisible({ timeout: 10000 })
    await expect(page.getByRole('button', { name: 'Back into the shadows' })).toHaveCount(0)
    await demo.show(said)
  }, { cleanup })
})
