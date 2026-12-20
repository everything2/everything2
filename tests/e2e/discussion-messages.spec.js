const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { NODELETS, getNodelets, setNodelets, messageTexts } = require('./fixtures/messages')

/**
 * Virgil's messages about usergroup discussions, between two members in two browsers (#4935).
 *
 * The starter opens a new discussion in their usergroup from Usergroup discussions, with
 * "Announce new discussion to usergroup" ticked (the default). The other member finds
 * Virgil's "Make it known, ... just started a new discussion" in their messages, follows its
 * link to the discussion, and replies through the reply form. The starter then finds
 * "Attention, ... just replied to ..." in their messages, and its link leads back to the
 * thread with the reply in it.
 *
 * Users: throwaway e2e_tmp_* members and their own usergroup, made and removed by
 * tools/e2e-member.pl (pw "blah"), so no one else's inbox is touched.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('announcing a discussion and replying to it message the other member', async ({ browser }) => {
  const starter = await demo.actor(browser, 'the starter', '#38495e')
  const member = await demo.actor(browser, 'another member', '#2f6f8f')
  const n = Date.now() % 1e5
  const names = { starter: `e2e_tmp_dms${n}`, member: `e2e_tmp_dmm${n}`, group: `e2e_tmp_dmg${n}` }
  const title = `Picnic plans ${n}`
  const replyTitle = `re: ${title}`
  let discId

  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${names.member} ${names.starter}`,
    'removes the test members, their usergroup and the discussion', { result: (o) => o.trim().replace(/\n/g, ', ') })

  // Virgil's message containing `text`, in the actor's messages (sidebar nodelet, or the phone's Inbox)
  const virgilMessage = async (actor, text) => {
    const msg = (await messageTexts(actor)).filter({ hasText: text })
    await expect(msg, `a message saying "${text}"`).toHaveCount(1, { timeout: 10000 })
    return msg
  }
  const firstPost = 'Saturday at the lake?'
  // the discussion page, recognised by its first post
  const discussion = (page) => page.locator('.debate__main-content')

  await demo.scenario('discussion-messages', [starter, member], async () => {
    await demo.shell(member,
      `${MEMBER_TOOL} create ${names.starter} --new-usergroup ${names.group} && ` +
      `${MEMBER_TOOL} create ${names.member} --usergroup ${names.group}`,
      'makes two members who share a new usergroup', { result: () => `usergroup ${names.group}` })

    await Promise.all([loginAs(starter.page, names.starter, 'blah'), loginAs(member.page, names.member, 'blah')])
    for (const a of [starter, member]) {
      const ids = await getNodelets(a.page)
      if (!ids.includes(NODELETS.messages)) await setNodelets(a.page, [NODELETS.messages, ...ids])
      await a.page.goto('/') // warm workers, the way members arrive
    }

    // 1. The starter opens a discussion with the announcement ticked.
    const sp = starter.page
    await demo.step(sp, 'opens Usergroup discussions')
    await sp.goto('/title/Usergroup%20discussions')
    const form = sp.locator('.ug-discussions__new-discussion')
    await form.waitFor({ timeout: 10000 })
    await demo.step(sp, 'starts a discussion, announced to the group')
    await sp.locator('.ug-discussions__title-input').fill(title)
    await expect(form.locator('.ug-discussions__select option:checked')).toHaveText(names.group)
    await expect(form.getByLabel('Announce new discussion to usergroup')).toBeChecked()
    await form.locator('.ug-discussions__editor-wrapper .ProseMirror').click()
    await sp.keyboard.type(firstPost, { delay: demo.DEMO ? 40 : 0 })
    const created = sp.waitForResponse((r) => r.url().includes('/api/debatecomments/action/create'), { timeout: 10000 })
    await demo.click(sp.locator('.ug-discussions__submit-btn'))
    const body = await (await created).json()
    expect(body.success, 'the discussion is created').toBe(1)
    discId = body.node_id
    await sp.waitForURL(new RegExp(`node_id=${discId}`), { timeout: 10000 })
    await expect(discussion(sp)).toContainText(firstPost, { timeout: 10000 })

    // 2. The other member gets Virgil's announcement and follows it.
    const mp = member.page
    await demo.step(mp, 'reloads: Virgil has announced the discussion')
    await mp.reload()
    const announced = await virgilMessage(member, 'just started a new discussion')
    await expect(announced).toContainText(`Make it known, ${names.starter} just started a new discussion: ${names.group}: ${title}.`)
    await demo.show(announced)

    await demo.step(mp, 'follows the link to the discussion')
    await demo.click(announced.getByRole('link', { name: `${names.group}: ${title}` }))
    await expect(discussion(mp)).toContainText(firstPost, { timeout: 10000 })
    await demo.show(discussion(mp))

    // 3. ... and replies through the reply form.
    await demo.step(mp, 'clicks Reply')
    await demo.click(mp.locator('.debate__start-reply-link'))
    await mp.waitForSelector('.dc-edit__form', { timeout: 10000 })
    await demo.step(mp, 'writes the reply and posts it')
    await mp.fill('.dc-edit__input', replyTitle)
    await mp.locator('.dc-edit__editor-wrapper .ProseMirror').click()
    await mp.keyboard.type("I'll bring the sandwiches.", { delay: demo.DEMO ? 40 : 0 })
    const replied = mp.waitForResponse((r) => /\/api\/debatecomments\/\d+\/action\/reply/.test(r.url()), { timeout: 10000 })
    await demo.click(mp.locator('.dc-edit__save-btn'))
    expect((await (await replied).json()).success, 'the reply is posted').toBe(1)
    await expect(mp.locator('.debate__replies')).toContainText(replyTitle, { timeout: 10000 })

    // 4. The starter hears about the reply, and the link leads to it.
    await demo.step(sp, 'reloads: Virgil says someone replied')
    await sp.reload()
    const replyMsg = await virgilMessage(starter, 'just replied to')
    await expect(replyMsg).toContainText(`Attention, ${names.member} just replied to ${title}.`)
    await demo.show(replyMsg)

    await demo.step(sp, 'follows the link back to the thread')
    await demo.click(replyMsg.getByRole('link', { name: title }))
    await expect(discussion(sp)).toContainText(firstPost, { timeout: 10000 })
    const thread = sp.locator('.debate__replies')
    await expect(thread).toContainText(replyTitle)
    await demo.show(thread)

    // The replier gets no message about their own reply; the announcement is still their only one.
    await mp.reload()
    await expect((await messageTexts(member)).filter({ hasText: 'just replied to' })).toHaveCount(0)
  }, { cleanup })
})
