const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The chatterbox shows a member's chat state (#4868), and says why a line wasn't posted (#5107).
 *
 * A member says hello twice, and the second is refused as a repeat. A bare /roll answers with how
 * it's used. Both stay in the input. /help says that it was sent.
 *
 * A member types /chatteroff: the chatterbox says chatter is off (without a reload), and plain
 * chatter is refused with a reason that names /chatteron. After a reload it still says so. Then
 * /chatteron brings the chatter back. A chat suspension and a borg, set by the harness, each
 * show their notice after a reload.
 *
 * Desktop uses the Chatterbox nodelet; on a phone (E2E_DEMO_DEVICE=mobile) the bottom nav's Chat
 * drawer. User: normaluser9 (pw "blah"); no other spec changes its chat state. The harness puts
 * everything back after.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER = 'normaluser9'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const perl = (code) => `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user"); ${code}'`
const setVars = (code) => perl(`my $v = Everything::Settings->of($u); ${code}; Everything::Settings->save($u, $v); print "done"`)

/** The chatterbox controls for this actor's device. */
function chat(actor) {
  const { page } = actor
  const mobile = actor.device === 'mobile'
  return {
    async open() {
      if (!mobile) return page.locator('#chatterbox_chatter').waitFor({ timeout: 10000 })
      await demo.click(page.locator('.mobile-bottom-nav button', { hasText: 'Chat' }))
      await page.locator('.mobile-chat-input, .mobile-chat-borged-message').first().waitFor({ timeout: 10000 })
    },
    async say(text) {
      const input = page.locator(mobile ? '.mobile-chat-input' : '#message')
      await input.fill(text)
      const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
      await demo.click(page.locator(mobile ? '.mobile-chat-send-btn' : '#chatterbox_input_form button[type="submit"]').first())
      return (await reply).json()
    },
    input: page.locator(mobile ? '.mobile-chat-input' : '#message'),
    sent: page.locator(mobile ? '.mobile-chat-notice--success' : '.chatter-status-message--success'),
    chatterOff: page.locator(mobile ? '.mobile-chat-off' : '.chatter-off-warning'),
    quiet: page.locator(mobile ? '.mobile-modal-empty' : '#chatterbox_chatter .chatter-empty'),
    error: page.locator(mobile ? '.mobile-modal-error' : '.chatter-status-message--error'),
    suspended: page.locator(mobile ? '.mobile-chat-suspended-message' : '.chatter-suspended-notice'),
    borged: page.locator(mobile ? '.mobile-chat-borged-message' : '.chatter-borg-warning'),
  }
}

test('the chatterbox shows chatter off, a chat suspension and a borg', async ({ browser }) => {
  const member = await demo.actor(browser, `${MEMBER} (member)`, '#38495e')
  const token = `chatstate${Date.now()}`

  const cleanup = async () => {
    await demo.shell(member, perl(`my $v = Everything::Settings->of($u); delete @$v{qw(publicchatteroff borged numborged)}; Everything::Settings->save($u, $v); ` +
      `$DB->sqlDelete("suspension", "suspension_user=$u->{node_id}"); $DB->sqlDelete("message", "for_user=$u->{node_id}"); $DB->sqlDelete("message", "msgtext LIKE \\"%${token}%\\""); print "put back"`),
      'turns chatter back on and removes the suspension and borg', { result: (o) => o.trim() })
  }

  await demo.scenario('chatterbox-states', [member], async () => {
    await loginAs(member.page, MEMBER, 'blah')
    await member.page.goto('/')
    let ui = chat(member)
    await ui.open()

    await demo.step(member.page, 'says hello')
    expect((await ui.say(`hello again ${token}`)).success).toBe(1)
    await demo.step(member.page, 'says the same thing again')
    expect((await ui.say(`hello again ${token}`)).success).toBe(0)
    await expect(ui.error, 'it says that was a repeat').toContainText('You just said that', { timeout: 10000 })
    await expect(ui.input, 'what was typed is still there').toHaveValue(`hello again ${token}`)
    await demo.show(ui.error)

    await demo.step(member.page, 'types /roll with no dice')
    expect((await ui.say('/roll')).success).toBe(0)
    await expect(ui.error, 'it shows how to roll').toContainText('Usage: /roll 3d6', { timeout: 10000 })
    await demo.show(ui.error)

    await demo.step(member.page, 'types /help')
    expect((await ui.say('/help')).success).toBe(1)
    await expect(ui.sent, 'it says where the help went').toContainText('Help sent to your messages', { timeout: 2500 })
    await expect(ui.input).toHaveValue('')

    await demo.step(member.page, 'types /chatteroff')
    expect((await ui.say('/chatteroff')).public_chatter_off).toBe(1)
    await expect(ui.chatterOff, 'the chatterbox says chatter is off').toContainText('You have chatter off', { timeout: 10000 })
    await expect(ui.quiet).toHaveCount(0)
    await demo.show(ui.chatterOff)

    await demo.step(member.page, 'says hello while chatter is off')
    expect((await ui.say(`hello ${token}`)).success).toBe(0)
    await expect(ui.error, 'it says why the message was not posted').toContainText('Public chatter is off', { timeout: 10000 })
    await expect(ui.error).toContainText('/chatteron')
    await demo.show(ui.error)

    await demo.step(member.page, 'reloads the page')
    await member.page.reload()
    ui = chat(member)
    await ui.open()
    await expect(ui.chatterOff, 'still off after a reload').toBeVisible({ timeout: 10000 })
    await demo.show(ui.chatterOff)

    await demo.step(member.page, 'types /chatteron')
    expect((await ui.say('/chatteron')).public_chatter_off).toBe(0)
    await expect(ui.chatterOff, 'the chatter is back').toHaveCount(0, { timeout: 10000 })

    await demo.shell(member, perl(`my $s = $DB->getNode("chat", "sustype"); $DB->sqlInsert("suspension", { suspension_user => $u->{node_id}, suspension_sustype => $s->{node_id} }); print "suspended"`),
      `suspends ${MEMBER} from public chat`, { result: (o) => o.trim() })
    await demo.step(member.page, 'reloads the page')
    await member.page.reload()
    ui = chat(member)
    await ui.open()
    await expect(ui.suspended, 'the chatterbox shows the suspension').toContainText('suspended from public chat', { timeout: 10000 })
    await demo.show(ui.suspended)
    await demo.shell(member, perl(`$DB->sqlDelete("suspension", "suspension_user=$u->{node_id}"); print "lifted"`),
      'lifts the suspension', { result: (o) => o.trim() })

    await demo.shell(member, setVars('$v->{borged} = time; $v->{numborged} = 1'), `borgs ${MEMBER}`, { result: (o) => o.trim() })
    await demo.step(member.page, 'reloads the page')
    await member.page.reload()
    ui = chat(member)
    await ui.open()
    await expect(ui.borged, 'the chatterbox shows the borg').toContainText('borged', { timeout: 10000 })
    await demo.show(ui.borged)
  }, { cleanup })
})
