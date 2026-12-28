const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * On a phone, the chat shows the room the member is in, also when the page they're on has just moved
 * them.
 *
 * A member says something outside, goes into a room and opens the chat: what they said isn't there.
 * They open Go Outside, then the chat on that same page: it is.
 *
 * User: normaluser19 (pw "blah"); no other spec moves it between rooms. The harness puts it back
 * outside and removes its message.
 *
 * Watch it: `./tools/e2e-demo.sh phone-chat-room`
 */
test.setTimeout(demo.DEMO ? 180000 : 90000)

const MEMBER = 'normaluser19'
const ROOM = 'Political Asylum'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('the chat on a phone follows the member out of a room', async ({ browser }) => {
  const member = await demo.actor(browser, `${MEMBER} (member)`, '#38495e', { device: 'mobile' })
  const { page } = member
  const text = `hello from outside ${Date.now()}`
  const wait = { timeout: 15000 }
  const said = page.locator('.mobile-chat-list').getByText(text)

  const openChat = async () => {
    const loaded = page.waitForResponse((r) => r.url().includes('/api/chatter/?'), wait)
    await demo.click(page.getByRole('button', { name: /Chat$/ }))
    await (await loaded).finished()
  }
  const cleanup = async () => {
    await demo.shell(member, `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user"); ` +
      `$APP->get_blessed_node($u)->change_room(0, 1); $DB->sqlDelete("message", "msgtext=\\"${text}\\""); print "put back"'`,
    'moves the member back outside and removes the message', { result: (o) => o.trim() })
  }

  await demo.scenario('phone-chat-room', [member], async () => {
    await loginAs(page, MEMBER, 'blah')
    await demo.step(page, 'opens the chat outside and says hello')
    await openChat()
    await page.locator('.mobile-modal-drawer textarea, .mobile-modal-drawer input[type="text"]').first().fill(text)
    await page.keyboard.press('Enter')
    await expect(said).toBeVisible(wait)
    await demo.show(said)

    await demo.shell(member, `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user"); ` +
      `$APP->get_blessed_node($u)->change_room($DB->getNode("${ROOM}", "room")->{node_id}, 1); print "in ${ROOM}"'`,
    `puts the member in ${ROOM}`, { result: (o) => o.trim() })
    await page.goto('/')
    await demo.step(page, 'in the room, the chat has only what was said there')
    await openChat()
    await expect(page.locator('.mobile-chat-list')).not.toContainText('Loading', wait)
    await expect(said).toHaveCount(0)
    await demo.show(page.locator('.mobile-chat-list'))

    await demo.step(page, 'opens Go Outside')
    await page.goto('/title/Go%20Outside')
    await expect(page.getByText('You step outside. You see many noders here.')).toBeVisible(wait)
    await demo.show(page.locator('.go-outside'))
    await demo.step(page, 'and the chat is the one outside, without a reload')
    await openChat()
    await expect(said).toBeVisible(wait)
    await demo.show(said)
  }, { cleanup })
})
