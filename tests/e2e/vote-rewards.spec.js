const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Voting on writeups earns the author XP and the voter GP.
 *
 * A reader upvotes two of a writer's writeups, and the writer's Epicenter says they gained 2
 * experience points. The reader changes one vote to a downvote, and the writer's My Big Writeup List
 * counts one up and one down. The reader then upvotes the rest, and their Epicenter says they
 * gained GP: each new vote has a 40% chance, so 16 votes earn nothing about once in 3,500 runs.
 *
 * Users: normaluser2 (the writer) and normaluser5 (the reader), both pw "blah"; no other spec uses
 * them. The harness makes the writeups, gives the writer 100 XP and the reader votes, and puts it
 * all back after. (Not 0 XP: the Epicenter doesn't report a gain from 0.)
 * Desktop only: phones have no Epicenter. Watch: `./tools/e2e-demo.sh vote-rewards`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const WRITER = 'normaluser2'
const READER = 'normaluser5'
const WRITEUPS = 16

test('upvotes earn the writer XP, and voting earns the reader GP', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const writer = await demo.actor(browser, `${WRITER} (the writer)`, '#38495e')
  const reader = await demo.actor(browser, `${READER} (a reader)`, '#2f6f8f')
  const title = `Voting check ${Date.now() % 1e9}`
  let made

  const cleanup = async () => {
    if (!made) return
    await demo.shell([writer, reader],
      `${PERL} 'initEverything("everything"); ` +
      `$DB->sqlDelete("vote", "vote_id IN (${made.ids.join(',')})"); ` +
      `for my $id (${[...made.ids, made.e2node].join(', ')}) { my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } ` +
      `my $w = $DB->getNode("${WRITER}", "user"); $w->{experience} = ${made.xp}; $DB->updateNode($w, -1); ` +
      `my $r = $DB->getNode("${READER}", "user"); @$r{qw(GP votesleft)} = (${made.gp}, ${made.votes}); $DB->updateNode($r, -1); ` +
      `print "put back"'`,
      'removes the writeups and puts both balances back', { result: (o) => o.trim() })
  }

  // Votes with the buttons on the nth writeup; resolves once the vote is saved.
  const vote = async (n, button) => {
    const saved = reader.page.waitForResponse((r) => r.url().includes('/api/vote/writeup/'), { timeout: 10000 })
    await button(reader.page.locator('.vote_buttons').nth(n))
    expect((await (await saved).json()).success, 'the vote is saved').toBe(1)
  }

  await demo.scenario('vote-rewards', [writer, reader], async () => {
    // Sign in first: the first visit of the day tops up votes, which would replace the harness's
    await Promise.all([loginAs(writer.page, WRITER, 'blah'), loginAs(reader.page, READER, 'blah')])
    await Promise.all([writer.page.goto('/'), reader.page.goto('/')]) // warm workers, the way members arrive

    const out = await demo.shell([writer, reader],
      `${PERL} 'initEverything("everything"); my $w = $DB->getNode("${WRITER}", "user"); my $r = $DB->getNode("${READER}", "user"); ` +
      `my $thing = $DB->getNode("thing", "writeuptype"); my $e = $DB->insertNode("${title}", "e2node", $w, {}, 1); ` +
      `my @ids = map { $DB->insertNode("${title} (thing)", "writeup", $w, { parent_e2node => $e, wrtype_writeuptype => $thing->{node_id}, ` +
      `doctext => "<p>Writeup number $_.</p>" }, 1) } 1 .. ${WRITEUPS}; ` +
      `$DB->insertIntoNodegroup($DB->getNodeById($e), -1, $_) for @ids; ` +
      `print "made=$e:", join(",", @ids), ":", join(":", $w->{experience}, $r->{GP}, $r->{votesleft}); ` +
      `$w->{experience} = 100; $DB->updateNode($w, -1); $r->{votesleft} = 30; $DB->updateNode($r, -1)'`,
      `gives ${WRITER} ${WRITEUPS} writeups and 100 XP, and ${READER} 30 votes`, { result: () => 'done' })
    const m = /made=(\d+):([\d,]+):(-?\d+):(-?\d+):(-?\d+)/.exec(out)
    expect(m, 'the harness made the writeups').toBeTruthy()
    made = { e2node: Number(m[1]), ids: m[2].split(',').map(Number), xp: m[3], gp: m[4], votes: m[5] }
    expect(made.ids.length).toBe(WRITEUPS)

    await writer.page.goto('/') // the writer has seen their 100 XP
    await reader.page.goto(`/node/${made.e2node}`)
    await expect(reader.page.locator('.vote_buttons')).toHaveCount(WRITEUPS, { timeout: 10000 })

    await demo.step(reader.page, 'upvotes two writeups')
    await vote(0, (b) => demo.click(b.getByTitle('Upvote')))
    await vote(1, (b) => demo.click(b.getByTitle('Upvote')))

    await demo.step(writer.page, 'loads a page')
    await writer.page.goto('/')
    const gained = writer.page.locator('#epicenter #experience')
    await expect(gained, 'the writer gained XP').toContainText('2 experience points', { timeout: 10000 })
    await demo.show(gained)

    await demo.step(reader.page, 'changes the second vote to a downvote')
    await vote(1, (b) => demo.click(b.getByTitle('Downvote')))

    await demo.step(writer.page, 'opens My Big Writeup List')
    await writer.page.goto('/title/My%20Big%20Writeup%20List')
    const rows = writer.page.locator('.my-big-writeup-list__td--small')
    await expect(rows.filter({ hasText: '+1/-0' }), 'one writeup is upvoted').toHaveCount(1, { timeout: 10000 })
    await expect(rows.filter({ hasText: '+0/-1' }), 'one writeup is downvoted').toHaveCount(1)
    await demo.show(rows.filter({ hasText: '+1/-0' }))
    await demo.show(rows.filter({ hasText: '+0/-1' }))

    await demo.step(reader.page, 'upvotes the rest')
    for (let n = 2; n < WRITEUPS; n++) await vote(n, (b) => b.getByTitle('Upvote').click({ timeout: 10000 }))

    await demo.step(reader.page, 'loads a page')
    await reader.page.goto('/')
    const gp = reader.page.locator('#epicenter #gp')
    await expect(gp, 'the reader gained GP').toContainText(/You gained \d+ GP/, { timeout: 10000 })
    await demo.show(gp)
    const left = reader.page.locator('#epicenter #votesleft')
    await expect(left, 'each new vote used one, the changed vote none').toHaveText(String(30 - WRITEUPS))
    await demo.show(left)
  }, { cleanup })
})
