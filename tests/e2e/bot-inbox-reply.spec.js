const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const { NODELETS, getNodelets, setNodelets, sendMessage, replyTo } = require('./fixtures/messages')
const demo = require('./fixtures/demo')

/**
 * Staff answer mail sent to a bot account from the bot's shared inbox.
 *
 * A member writes to Cool Man Eddie. An admin opens Cool Man Eddie's inbox from Message Inbox,
 * finds the message and replies as Cool Man Eddie; the member gets the reply from the bot.
 *
 * Users: normaluser11 (pw "blah", the member) and e2e_admin (pw "test123", an admin). The
 * harness puts the Messages nodelet in normaluser11's sidebar and restores it after, and deletes
 * this run's messages.
 * Watch: `./tools/e2e-demo.sh bot-inbox-reply`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const BOT = 'Cool Man Eddie'

test('an admin answers a member from a bot inbox', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const member = await demo.actor(browser, 'normaluser11 (a member)', '#38495e')
  const admin = await demo.actor(browser, 'e2e_admin (an admin)', '#2f6f8f')
  const token = `bot-inbox-${Date.now()}`
  let savedNodelets

  const cleanup = async () => {
    if (savedNodelets) await setNodelets(member.page, savedNodelets).catch(() => {})
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); ` +
      `my $n = $DB->sqlDelete("message", "msgtext LIKE \\"%${token}%\\""); ` +
      `my $o = $DB->sqlDelete("message_outbox", "msgtext LIKE \\"%${token}%\\""); print "deleted this run\\x27s messages"'`,
      "deletes this run's messages", { result: (o) => o.trim() })
  }

  await demo.scenario('bot-inbox-reply', [member, admin], async () => {
    await Promise.all([loginAs(member.page, 'normaluser11', 'blah'), loginAs(admin.page, 'e2e_admin', 'test123')])
    await Promise.all([member.page.goto('/'), admin.page.goto('/')]) // warm workers

    savedNodelets = await getNodelets(member.page)
    if (!savedNodelets.includes(NODELETS.messages)) {
      await setNodelets(member.page, [...savedNodelets, NODELETS.messages])
      await demo.note(member, 'TEST HARNESS', "adds the Messages nodelet to normaluser11's sidebar")
      await member.page.reload()
    }

    await demo.step(member.page, `writes to ${BOT}`)
    await sendMessage(member, BOT, [`Question for the editors ${token}`])

    await demo.step(admin.page, `opens ${BOT}'s inbox in Message Inbox`)
    await admin.page.goto(`/title/Message+Inbox?spy_user=${encodeURIComponent(BOT)}`)
    const question = admin.page.locator('.message-inbox .message-list-content', { hasText: `Question for the editors ${token}` }).first()
    await expect(question, "the member's message is in the bot's inbox").toBeVisible({ timeout: 10000 })
    await demo.show(question)

    await demo.step(admin.page, `replies as ${BOT}`)
    await replyTo(admin.page, question, [`Answered ${token}`], { expectTo: 'normaluser11' })

    await demo.step(member.page, 'opens Message Inbox')
    await member.page.goto('/title/Message+Inbox')
    const answer = member.page.locator('.message-inbox .message-list-content', { hasText: `Answered ${token}` }).first()
    await expect(answer, 'the reply arrives').toBeVisible({ timeout: 10000 })
    const item = answer.locator('xpath=ancestor::*[.//button[contains(@class,"message-list-action-btn--reply")]][1]')
    await expect(item, `it comes from ${BOT}`).toContainText(BOT)
    await demo.show(item)
  }, { cleanup })
})
