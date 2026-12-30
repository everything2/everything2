const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A room's topic reads as it was typed (#5026).
 *
 * A chanop goes into a room and sets its topic with /topic: a "<3", a [link] and bold. The chatterbox
 * shows a heart, a working link and bold, not the codes they're saved with. An old topic with a
 * character that turns text around shows without it.
 *
 * User: genericchanop (pw "blah"); room: Noders Nursery. No other spec uses either. The harness puts
 * the chanop back outside and the old topic back.
 *
 * Watch it: `./tools/e2e-demo.sh room-topic`
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const CHANOP = 'genericchanop'
const ROOM = 'Noders Nursery'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const SETUP = `initEverything("everything"); my $u = $DB->getNode("${CHANOP}", "user"); my $r = $DB->getNode("${ROOM}", "room"); ` +
  'my $s = $DB->getNode("Room topics", "setting"); my $t = Everything::Settings->of($s);'

test('a room topic reads as it was typed', async ({ browser }) => {
  const chanop = await demo.actor(browser, `${CHANOP} (chanop)`, '#38495e')
  const { page } = chanop
  const topic = page.locator('.chatter-topic')
  const n = Date.now() % 1e6
  let old

  const setTopic = (value, what) => demo.shell(chanop, `${PERL} '${SETUP} $t->{$r->{node_id}} = pack("H*", "${Buffer.from(value).toString('hex')}"); ` +
    `Everything::Settings->save($s, $t); print "saved"'`, what, { result: (o) => o.trim() })
  const cleanup = async () => {
    await demo.shell(chanop, `${PERL} '${SETUP} $APP->get_blessed_node($u)->change_room(0, 1); print "outside"'`, 'moves the chanop back outside', { result: (o) => o.trim() })
    if (old !== undefined) await setTopic(old, "puts the room's topic back")
  }

  await demo.scenario('room-topic', [chanop], async () => {
    old = Buffer.from((await demo.shell(chanop, `${PERL} '${SETUP} $APP->get_blessed_node($u)->change_room($r->{node_id}, 1); print unpack("H*", $t->{$r->{node_id}} // "")'`,
      `puts the chanop in ${ROOM}`, { result: () => `in ${ROOM}` })).trim(), 'hex').toString()

    await loginAs(page, CHANOP, 'blah')
    await page.goto('/')
    await expect(topic).toContainText(ROOM, { timeout: 10000 })

    await demo.step(page, 'types a topic with a heart, a link and bold')
    await page.locator('#message').fill(`/topic We <3 [tea], <b>no spilling</b> ${n}`)
    const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
    await demo.click(page.locator('#chatterbox_input_form button[type="submit"]').first())
    expect((await (await reply).json()).success).toBeTruthy()

    await demo.step(page, 'comes back later: it reads as it was typed')
    await page.goto('/')
    await expect(topic).toHaveText(`${ROOM}: We <3 tea, no spilling ${n}`, { timeout: 10000 })
    await expect(topic.locator('b')).toHaveText('no spilling')
    await expect(topic.getByRole('link', { name: 'tea' })).toHaveAttribute('href', /\/title\/tea/)
    await demo.show(topic)

    await setTopic(`Test&#8238; Topic ${n}`, 'saves a topic like an old one, with a character that turns text around')
    await demo.step(page, 'an old topic with a stray code in it reads normally')
    await page.goto('/')
    await expect(topic).toHaveText(`${ROOM}: Test Topic ${n}`, { timeout: 10000 })
    await demo.show(topic)
  }, { cleanup })
})
