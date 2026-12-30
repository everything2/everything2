const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const { notificationsUI } = require('./fixtures/notifications')
const demo = require('./fixtures/demo')

/**
 * Members earn achievements again (#4866).
 *
 * A writer is one XP short of 1,000. A reader upvotes their writeup, the 1 XP from the vote
 * earns "Are You Experienced?", and the writer is notified. Opening My Achievements shows it
 * earned, and the page's own check finds nothing more, since the vote already awarded it. Then
 * the harness gives the writer 10,000 XP directly, the way XP from something without a check
 * arrives, and opening My Achievements awards "The Ultimate Experience" on the spot.
 *
 * Users: normaluser1 (the writer) and normaluser17 (the reader), both pw "blah". Other specs
 * only view normaluser1's settings page and have normaluser17 take a share link. The harness
 * makes the writeup, sets the balances, turns on the writer's achievement notification and
 * Notifications nodelet, and puts all of it back after.
 * Watch: `./tools/e2e-demo.sh achievements` (add E2E_DEMO_DEVICE=mobile for a phone).
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const WRITER = 'normaluser1'
const READER = 'normaluser17'
const NOTIFICATIONS_NODELET = 1930708
const FIRST = 'Are You Experienced?'
const SECOND = 'The Ultimate Experience'

test('votes and My Achievements award achievements', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const writer = await demo.actor(browser, `${WRITER} (the writer)`, '#38495e')
  const reader = await demo.actor(browser, `${READER} (a reader)`, '#2f6f8f')
  const title = `Achievement check ${Date.now() % 1e9}`
  let made
  let nodelets

  const FORGET_XP_ACHIEVEMENTS = '$DB->sqlDelete("achieved", "achieved_user=$w->{node_id} AND achieved_achievement IN (" . ' +
    'join(",", map { $DB->getNode($_, "achievement")->{node_id} } qw(experience01000 experience10000 experience50000)) . ")");'

  const cleanup = async () => {
    if (nodelets && !nodelets.includes(NOTIFICATIONS_NODELET)) {
      await writer.page.request.post('/api/nodelets', { data: { nodelet_ids: nodelets } }).catch(() => {})
    }
    if (!made) return
    await demo.shell([writer, reader],
      `${PERL} 'initEverything("everything"); ` +
      `$DB->sqlDelete("vote", "vote_id=${made.writeup}"); ` +
      `for my $id (${made.writeup}, ${made.e2node}) { my $n = $DB->getNodeById($id, "force") or next; $DB->nukeNode($n, -1, 1, 1) } ` +
      `my $w = $DB->getNode("${WRITER}", "user"); my $r = $DB->getNode("${READER}", "user"); ` +
      `my $ach = $DB->getNode("achievement", "notification"); ` +
      `${FORGET_XP_ACHIEVEMENTS} ` +
      `$DB->sqlDelete("notified", "user_id=$w->{node_id} AND notification_id=$ach->{node_id}"); ` +
      `my $v = Everything::Settings->of($w); my $s = ${JSON.stringify(made.settings)}; ` +
      `if (length $s) { $v->{settings} = $s } else { delete $v->{settings} } Everything::Settings->save($w, $v); ` +
      `$w->{experience} = ${made.xp}; $DB->updateNode($w, -1); $r->{votesleft} = ${made.votes}; $DB->updateNode($r, -1); ` +
      `print "put back"'`,
      'removes the writeup and achievements, and puts both members back', { result: (o) => o.trim() })
  }

  // Opens My Achievements and waits for the check it makes on opening
  const openMyAchievements = async () => {
    const checked = writer.page.waitForResponse((r) => r.url().includes('/api/achievements/check'), { timeout: 10000 })
    await writer.page.goto('/title/My%20Achievements')
    return (await checked).json()
  }
  const earned = writer.page.locator('.my-achievements__list--earned li')
  const toReach = writer.page.locator('.my-achievements__list--left li')

  await demo.scenario('achievements', [writer, reader], async () => {
    // Sign in first: the first visit of the day tops up votes, which would replace the harness's
    await Promise.all([loginAs(writer.page, WRITER, 'blah'), loginAs(reader.page, READER, 'blah')])
    await Promise.all([writer.page.goto('/'), reader.page.goto('/')]) // warm workers, the way members arrive

    const current = await (await writer.page.request.get('/api/nodelets')).json()
    nodelets = (current.nodelets || []).map((n) => Number(n.node_id))
    if (!nodelets.includes(NOTIFICATIONS_NODELET)) {
      const saved = await writer.page.request.post('/api/nodelets', { data: { nodelet_ids: [NOTIFICATIONS_NODELET, ...nodelets] } })
      expect((await saved.json()).success).toBeTruthy()
    }

    const out = await demo.shell([writer, reader],
      `${PERL} 'initEverything("everything"); use JSON; my $w = $DB->getNode("${WRITER}", "user"); my $r = $DB->getNode("${READER}", "user"); ` +
      `my $thing = $DB->getNode("thing", "writeuptype"); my $e = $DB->insertNode("${title}", "e2node", $w, {}, 1); ` +
      `my $wu = $DB->insertNode("${title} (thing)", "writeup", $w, { parent_e2node => $e, wrtype_writeuptype => $thing->{node_id}, doctext => "<p>Worth a vote.</p>" }, 1); ` +
      `$DB->insertIntoNodegroup($DB->getNodeById($e), -1, $wu); ` +
      `my $v = Everything::Settings->of($w); my $old = $v->{settings} // ""; ` +
      `print "made=$e:$wu:$w->{experience}:$r->{votesleft}:", encode_json([$old]); ` +
      `my $ach = $DB->getNode("achievement", "notification"); $v->{settings} = encode_json({ notifications => { $ach->{node_id} => 1 } }); Everything::Settings->save($w, $v); ` +
      // the daily job (t/279 runs it) may have awarded them already (#4913)
      `${FORGET_XP_ACHIEVEMENTS} ` +
      `$w->{experience} = 999; $DB->updateNode($w, -1); $r->{votesleft} = 10; $DB->updateNode($r, -1)'`,
      `gives ${WRITER} a writeup and 999 XP and turns on their achievement notification; gives ${READER} 10 votes`,
      { result: () => 'done' })
    const m = /made=(\d+):(\d+):(-?\d+):(-?\d+):(\[.*\])/.exec(out)
    expect(m, 'the harness made the writeup').toBeTruthy()
    made = { e2node: Number(m[1]), writeup: Number(m[2]), xp: m[3], votes: m[4], settings: JSON.parse(m[5])[0] }

    await demo.step(writer.page, 'opens My Achievements')
    await openMyAchievements()
    await expect(toReach.filter({ hasText: FIRST }), `"${FIRST}" is still to reach`).toHaveCount(1)
    await demo.show(toReach.filter({ hasText: FIRST }))

    await demo.step(reader.page, 'upvotes the writeup')
    await reader.page.goto(`/node/${made.e2node}`)
    const saved = reader.page.waitForResponse((r) => r.url().includes('/api/vote/writeup/'), { timeout: 10000 })
    await demo.click(reader.page.locator('.vote_buttons').first().getByTitle('Upvote'))
    expect((await (await saved).json()).success, 'the vote is saved').toBe(1)

    await demo.step(writer.page, 'loads a page')
    await writer.page.goto('/')
    const notifications = notificationsUI(writer)
    await notifications.open()
    const notice = notifications.entries.filter({ hasText: `You earned the ${FIRST} achievement!` })
    await expect(notice, 'the writer is told').toHaveCount(1, { timeout: 10000 })
    await expect(notice.getByRole('link', { name: FIRST }), 'which links to My Achievements').toHaveAttribute('href', /My(%20|\+| )Achievements/)
    await demo.show(notice)
    await notifications.close()

    await demo.step(writer.page, 'opens My Achievements again')
    const first = await openMyAchievements()
    expect(first.awarded, 'the vote already awarded it, so the page finds nothing new').toEqual([])
    await expect(earned.filter({ hasText: FIRST }), `"${FIRST}" is earned`).toHaveCount(1)
    await expect(writer.page.getByText(/You just earned/)).toHaveCount(0)
    await expect(writer.page.locator('.my-achievements').getByText('[THE IRON NODER', { exact: false }), 'links in displays are links').toHaveCount(0)
    await demo.show(earned.filter({ hasText: FIRST }))

    await demo.shell([writer], `${PERL} 'initEverything("everything"); my $w = $DB->getNode("${WRITER}", "user"); ` +
      `$w->{experience} = 10000; $DB->updateNode($w, -1); print "ok"'`,
      `gives ${WRITER} 10,000 XP directly, with no achievement check`, { result: () => 'done' })

    await demo.step(writer.page, 'opens My Achievements')
    const second = await openMyAchievements()
    expect(second.awarded.length, 'opening the page awards it').toBe(1)
    const newLine = writer.page.locator('.my-achievements__new')
    await expect(newLine).toHaveText('You just earned a new achievement!')
    await demo.show(newLine)
    await expect(earned.filter({ hasText: SECOND }), `"${SECOND}" is earned`).toHaveCount(1)
    await demo.show(earned.filter({ hasText: SECOND }))
  }, { cleanup })
})
