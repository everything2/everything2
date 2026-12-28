const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Chatterlight, the full-page chat, follows the member from room to room.
 *
 * A member opens it outside and talks. The heading says which room they're in. They pick another
 * room under Other Users: the heading and the chat change with it, without a reload, and what they
 * say next is said there. Going back outside brings back the first message and not the second.
 * Clicking a panel's title folds it.
 *
 * User: normaluser18 (pw "blah"); no other spec moves it between rooms. The harness puts it back
 * outside and removes its messages.
 *
 * Watch it: `./tools/e2e-demo.sh full-page-chat`
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER = 'normaluser18'
const ROOM = 'Political Asylum'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('full-page chat moves with the member', async ({ browser }) => {
  const member = await demo.actor(browser, `${MEMBER} (member)`, '#38495e')
  const { page } = member
  const token = `fullchat${Date.now()}`
  const chat = page.locator('.chatterlight__chat-area')
  const said = (text) => chat.locator('#chatterbox_chatter').getByText(`${text} ${token}`)

  const say = async (text) => {
    await chat.locator('#message').fill(`${text} ${token}`)
    const reply = page.waitForResponse((r) => r.url().includes('/api/chatter/create') && r.request().method() === 'POST')
    await demo.click(chat.locator('#chatterbox_input_form button[type="submit"]').first())
    expect((await (await reply).json()).success).toBeTruthy()
    await expect(said(text)).toBeVisible({ timeout: 10000 })
  }
  const moveTo = async (room) => {
    await page.locator('#otherusers-room-select').selectOption({ label: room }, { timeout: 10000 })
  }

  const cleanup = async () => {
    await demo.shell(member, `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user"); ` +
      `$APP->get_blessed_node($u)->change_room(0, 1); $DB->sqlDelete("message", "msgtext LIKE \\"%${token}%\\""); print "put back"'`,
    'moves the member back outside and removes the messages', { result: (o) => o.trim() })
  }

  await demo.scenario('full-page-chat', [member], async () => {
    await loginAs(page, MEMBER, 'blah')
    await demo.step(page, 'opens Chatterlight, the full-page chat')
    await page.goto('/node/fullpage/chatterlight')
    await expect(chat, 'the heading says where they are').toContainText('outside', { timeout: 10000 })
    await demo.step(page, 'says something outside')
    await say('hello from outside')
    await demo.show(said('hello from outside'))

    await demo.step(page, `picks ${ROOM} under Other Users`)
    await moveTo(ROOM)
    await expect(chat, 'the heading follows').toContainText(ROOM, { timeout: 10000 })
    await expect(said('hello from outside'), 'and so does the chat').toHaveCount(0, { timeout: 10000 })
    await demo.show(chat.locator('.nodelet_content > *').first())

    await demo.step(page, 'says something in the new room')
    await say('hello from the asylum')
    await demo.show(said('hello from the asylum'))

    await demo.step(page, 'goes back outside')
    await moveTo('outside')
    await expect(said('hello from outside')).toBeVisible({ timeout: 10000 })
    await expect(said('hello from the asylum')).toHaveCount(0)
    await demo.show(said('hello from outside'))

    await demo.step(page, 'folds the chat by clicking its title')
    const title = chat.locator('.nodelet_title')
    await demo.click(title)
    await expect(title).toHaveClass(/closed/, { timeout: 10000 })
  }, { cleanup })
})
