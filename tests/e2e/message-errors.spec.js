const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { openCompose } = require('./fixtures/messages')

/**
 * Sending a private message explains what went wrong (#4869).
 *
 * A member composes a message to a name nobody has, and the compose box says there's no user or
 * usergroup by that name (it used to say "HTTP 400: Bad Request"). They write to a member whose
 * name has a space, typed with an underscore the way /msg allows, and it's sent. Then that
 * member ignores them, and the compose box says so in the same words as /msg.
 *
 * Users: genericdocs (the sender, pw "blah") and "e2e user space" (the recipient); no other spec
 * sends messages between them. The harness adds and removes the ignore, and deletes the test
 * messages after.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const SENDER = 'genericdocs'
const RECIPIENT = 'e2e user space'

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const perl = (code) => `${PERL} 'initEverything("everything"); ${code}'`

const ids = `my $s = $DB->getNode("${SENDER}", "user"); my $r = $DB->getNode("${RECIPIENT}", "user");`

test('a message that cannot be sent says why', async ({ browser }) => {
  const token = `msgcheck${Date.now()}`
  const member = await demo.actor(browser, `${SENDER} (sender)`, '#38495e')

  const cleanup = async () => {
    await demo.shell(member, perl(`${ids} $DB->sqlDelete("messageignore", "messageignore_id=$r->{node_id} AND ignore_node=$s->{node_id}"); ` +
      `$DB->sqlDelete("message", "msgtext LIKE \\"%${token}%\\""); $DB->sqlDelete("message_outbox", "msgtext LIKE \\"%${token}%\\""); print "cleaned"`),
      'removes the ignore and the test messages', { result: (o) => o.trim() })
  }

  await demo.scenario('message-errors', [member], async () => {
    await loginAs(member.page, SENDER, 'blah')
    await member.page.goto('/title/Message+Inbox') // a warm worker, where members read messages

    // Compose to `to` without picking a suggestion, and press Send
    const send = async (to, text) => {
      await openCompose(member)
      const recipient = member.page.locator('.message-modal-input').first()
      await recipient.fill(to)
      await recipient.press('Escape')
      await member.page.locator('#message-modal-compose-textarea').fill(text)
      const reply = member.page.waitForResponse((r) => r.url().includes('/api/messages/create') && r.request().method() === 'POST')
      await demo.click(member.page.locator('.message-modal-btn--send'))
      return (await reply).json()
    }
    const closeCompose = async () => {
      await demo.click(member.page.locator('.message-modal-btn', { hasText: 'Cancel' }))
      await member.page.locator('#message-modal-compose-textarea').waitFor({ state: 'hidden', timeout: 10000 })
    }

    await demo.step(member.page, 'writes to a name nobody has')
    const missing = `nobody_${token}`
    expect((await send(missing, `hello ${token}`)).success).toBe(0)
    const error = member.page.locator('.message-modal-error')
    await expect(error, 'the compose box says there is no such user').toHaveText(`There's no user or usergroup called "${missing}".`, { timeout: 10000 })
    await expect(error).not.toContainText('HTTP')
    await demo.show(error)
    await closeCompose()

    await demo.step(member.page, `writes to "${RECIPIENT}" as ${RECIPIENT.replace(/ /g, '_')}, the way /msg allows`)
    expect((await send(RECIPIENT.replace(/ /g, '_'), `first ${token}`)).success, 'the message is sent').toBe(1)
    await member.page.locator('#message-modal-compose-textarea').waitFor({ state: 'hidden', timeout: 10000 })
    await member.page.goto('/title/Message+Inbox')
    await demo.click(member.page.getByRole('button', { name: /Sent/ }).first())
    const sent = member.page.locator('.message-inbox').getByText(`you said "first ${token}" to ${RECIPIENT}`)
    await expect(sent, 'it is in their Sent messages').toBeVisible({ timeout: 10000 })
    await expect(member.page.locator('.message-inbox').getByText(`hello ${token}`),
      'the message to nobody was not sent, so it is not there').toHaveCount(0)
    await demo.show(sent)

    await demo.shell(member, perl(`${ids} $DB->sqlInsert("messageignore", { messageignore_id => $r->{node_id}, ignore_node => $s->{node_id} }); print "ignored"`),
      `${RECIPIENT} ignores ${SENDER}`, { result: (o) => o.trim() })

    await demo.step(member.page, `writes to ${RECIPIENT} again`)
    expect((await send(RECIPIENT, `second ${token}`)).success).toBe(0)
    await expect(error, 'the compose box says they are ignoring you').toHaveText(`${RECIPIENT} is ignoring you`, { timeout: 10000 })
    await demo.show(error)
    await closeCompose()
  }, { cleanup })
})
