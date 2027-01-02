const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { notificationsUI } = require('./fixtures/notifications')

/**
 * Editors who follow removals hear about them.
 *
 * One editor removes a member's writeup from the writeup's Admin tools, with a reason. Another
 * editor, who follows "an editor removes a writeup", reloads and their notifications say who
 * removed which writeup, whose it was and why.
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah"): the
 * author (with one writeup) and two Content Editors. Desktop shows the Notifications nodelet; on a
 * phone (E2E_DEMO_DEVICE=mobile) they're behind the bottom nav's Notify button.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const NOTIFICATIONS_NODELET = 1930708
const EDITOR_REMOVED = 2047070 // the "editor removed writeup" notification node
const AUTHOR_REMOVED = 2047531 // the "author removed writeup" notification node

test('an editor removing a writeup notifies the editors who follow removals', async ({ browser }) => {
  const remover = await demo.actor(browser, 'an editor', '#2f6f8f')
  const follower = await demo.actor(browser, 'an editor who follows removals', '#38495e')
  const n = Date.now() % 1e5
  const names = { author: `e2e_tmp_rmau${n}`, remover: `e2e_tmp_rmed${n}`, follower: `e2e_tmp_rmfo${n}` }
  const reason = `copied from elsewhere ${n}`
  let made

  const cleanup = async () => {
    if (made) {
      await demo.shell([remover, follower], `${PERL} 'initEverything("everything"); ` +
        `$DB->sqlDelete("notified", "args LIKE " . $DB->quote("%\\"writeup_id\\":${made.writeup}%"))'`,
        'removes the notification')
    }
    await demo.shell([remover, follower], `${MEMBER_TOOL} remove ${names.author} ${names.remover} ${names.follower}`,
      'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })
  }

  await demo.scenario('writeup-removal-notification', [remover, follower], async () => {
    const out = await demo.shell([remover, follower],
      `${MEMBER_TOOL} create ${names.author} --writeup && ` +
      `${MEMBER_TOOL} create ${names.remover} --usergroup "Content Editors" && ` +
      `${MEMBER_TOOL} create ${names.follower} --usergroup "Content Editors"`,
      'makes an author with a writeup, and two editors', { result: (o) => o.trim().split('\n').length + ' members' })
    made = JSON.parse(out.trim().split('\n')[0])
    expect(made.writeup, 'the author has a writeup').toBeTruthy()

    await Promise.all([loginAs(remover.page, names.remover, 'blah'), loginAs(follower.page, names.follower, 'blah')])
    await Promise.all([remover.page.goto('/'), follower.page.goto('/')]) // warm workers, the way members arrive

    // The follower shows the Notifications nodelet and follows both kinds of removal
    for (const [path, data] of [
      ['/api/nodelets', { nodelet_ids: [NOTIFICATIONS_NODELET] }],
      ['/api/preferences/notifications', { notifications: { [EDITOR_REMOVED]: 1, [AUTHOR_REMOVED]: 1 } }],
    ]) {
      const resp = await follower.page.request.post(path, { data })
      expect((await resp.json()).success, `${path} saved`).toBeTruthy()
    }
    await follower.page.reload()
    await demo.step(follower.page, 'follows "an editor removes a writeup"')
    const notes = notificationsUI(follower)
    await demo.show(notes.handle)

    await demo.step(remover.page, "opens the member's writeup")
    await remover.page.goto(`/node/${made.e2node}`)
    const writeup = remover.page.locator(`#writeup_${made.writeup}`)
    await expect(writeup).toBeVisible({ timeout: 10000 })

    await demo.step(remover.page, 'opens Admin tools and removes it, with a reason')
    await demo.click(writeup.getByTitle('Admin tools'))
    await remover.page.getByPlaceholder('Reason for removal').fill(reason)
    const removed = remover.page.waitForResponse((r) => r.url().includes(`/api/admin/writeup/${made.writeup}/remove`), { timeout: 10000 })
    await demo.click(remover.page.getByRole('button', { name: 'Remove writeup' }))
    expect((await (await removed).json()).success, 'the writeup is removed').toBe(1)
    const done = remover.page.getByText('This writeup was removed, and is a draft again.')
    await expect(done).toBeVisible({ timeout: 10000 })
    await demo.show(done)

    await demo.step(follower.page, 'reloads and opens notifications')
    await follower.page.reload()
    await notes.open()
    const notice = notes.entries.filter({ hasText: reason })
    await expect(notice, 'the removal is in their notifications').toHaveCount(1, { timeout: 10000 })
    await expect(notice).toContainText(`${names.remover} removed`)
    await expect(notice, 'naming whose writeup it was').toContainText(`by ${names.author}`)
    await demo.show(notice, 2500)
  }, { cleanup })
})
