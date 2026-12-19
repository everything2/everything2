const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Some writeups take no votes: Webster definitions, and writeups an editor has marked unvotable.
 *
 * An e2node holds three writeups by another member: an ordinary one, a definition and one marked
 * unvotable. A reader with votes sees vote buttons only on the ordinary writeup, upvotes it, and
 * its reputation shows. The harness then tries a vote on each of the other two through the vote
 * API, and both are refused with nothing spent.
 *
 * Users: two throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah").
 * Desktop and phone (E2E_DEMO_DEVICE=mobile).
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('vote buttons show only on writeups that take votes', async ({ browser }) => {
  const reader = await demo.actor(browser, 'a reader', '#38495e')
  const n = Date.now() % 1e5
  const names = { reader: `e2e_tmp_vrd${n}`, writer: `e2e_tmp_vwr${n}` }
  const title = `Unvotable check ${n}`
  let made

  const cleanup = async () => {
    if (made) {
      await demo.shell(reader, `${PERL} 'initEverything("everything"); ` +
        `$DB->sqlDelete("nodeparam", "node_id IN (${[made.e2node, ...Object.values(made.wu)].join(',')})")'`,
        'removes the unvotable mark')
    }
    await demo.shell(reader, `${MEMBER_TOOL} remove ${names.reader} ${names.writer}`,
      'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })
  }

  await demo.scenario('vote-unvotable', [reader], async () => {
    await demo.shell(reader, `${MEMBER_TOOL} create ${names.reader} --level 3 && ${MEMBER_TOOL} create ${names.writer}`,
      'makes a reader and a writer', { result: (o) => o.trim().split('\n').length + ' members' })
    await loginAs(reader.page, names.reader, 'blah')
    await reader.page.goto('/') // a warm worker, the way members arrive

    const out = await demo.shell(reader,
      `${PERL} 'initEverything("everything"); my $w = $DB->getNode("${names.writer}", "user"); ` +
      `my $r = $DB->getNode("${names.reader}", "user"); $r->{votesleft} = 5; $DB->updateNode($r, -1); ` +
      `my $e = $DB->insertNode("${title}", "e2node", $w, {}, 1); my %id; ` +
      `for my $t (["plain", "thing"], ["definition", "definition"], ["marked", "idea"]) { ` +
      `my $type = $DB->getNode($t->[1], "writeuptype"); ` +
      `$id{$t->[0]} = $DB->insertNode("${title} ($t->[1])", "writeup", $w, { parent_e2node => $e, ` +
      `wrtype_writeuptype => $type->{node_id}, doctext => "<p>The $t->[0] writeup.</p>" }, 1); ` +
      `$DB->insertIntoNodegroup($DB->getNodeById($e), -1, $id{$t->[0]}) } ` +
      `$APP->setParameter($id{marked}, $DB->getNode("root", "user"), "prevent_vote", 1); ` +
      `print "made=$e:$id{plain}:$id{definition}:$id{marked}"'`,
      'gives the reader 5 votes, and the writer an e2node with an ordinary writeup, a definition and one marked unvotable',
      { result: () => 'done' })
    const m = /made=(\d+):(\d+):(\d+):(\d+)/.exec(out)
    expect(m, 'the harness made the writeups').toBeTruthy()
    made = { e2node: Number(m[1]), wu: { plain: Number(m[2]), definition: Number(m[3]), marked: Number(m[4]) } }

    await demo.step(reader.page, 'opens the e2node')
    await reader.page.goto(`/node/${made.e2node}`)
    const writeup = (id) => reader.page.locator(`#writeup_${id}`)
    await expect(writeup(made.wu.plain)).toBeVisible({ timeout: 10000 })

    for (const which of ['definition', 'marked']) {
      await expect(writeup(made.wu[which]), `the ${which} writeup is shown`).toBeVisible()
      await expect(writeup(made.wu[which]).locator('.vote_buttons'), `the ${which} writeup has no vote buttons`).toHaveCount(0)
      await demo.show(writeup(made.wu[which]))
    }
    const buttons = writeup(made.wu.plain).locator('.vote_buttons')
    await expect(buttons, 'the ordinary writeup has vote buttons').toHaveCount(1)
    await demo.show(buttons)

    await demo.step(reader.page, 'upvotes the ordinary writeup')
    const saved = reader.page.waitForResponse((r) => r.url().includes(`/api/vote/writeup/${made.wu.plain}`), { timeout: 10000 })
    await demo.click(buttons.getByTitle('Upvote'))
    expect((await (await saved).json()).success, 'the vote is saved').toBe(1)
    const rep = writeup(made.wu.plain).getByText(/Rep: \+1/)
    await expect(rep, 'its reputation shows the vote').toBeVisible({ timeout: 10000 })
    await demo.show(rep)

    await demo.step(reader.page, 'tries to vote on the other two anyway')
    for (const which of ['definition', 'marked']) {
      const r = await reader.page.evaluate(async (id) => {
        const res = await fetch(`/api/vote/writeup/${id}`, {
          method: 'POST', credentials: 'same-origin',
          headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ weight: 1 }),
        })
        return res.json()
      }, made.wu[which])
      expect(r.success, `the vote on the ${which} writeup is refused`).toBeFalsy()
      expect(r.error).toMatch(/can't be voted on/)
    }
    const left = await demo.shell(reader,
      `${PERL} 'initEverything("everything"); print $DB->sqlSelect("votesleft", "user", "user_id=" . $DB->getNode("${names.reader}", "user")->{node_id})'`,
      'reads how many votes the reader has left', { result: (o) => `${o.trim()} left` })
    expect(Number(left.trim()), 'only the one real vote was spent').toBe(4)
  }, { cleanup })
})
