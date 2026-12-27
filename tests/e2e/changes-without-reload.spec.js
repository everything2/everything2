const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs, loginAsE2EAdmin } = require('./fixtures/auth')

/**
 * Changes show where they were made: the page isn't loaded again after them (#4586).
 *
 * e2e_admin drags one writeup above another and saves; the page behind the tools already has the
 * new order, and has it after a reload too. Then they forbid someone to post and allow them again.
 * A member leaves a usergroup from its page, which stops listing them.
 *
 * Each page is marked once open; the mark is still there after the change unless the page loaded again.
 *
 * Users: e2e_admin, and throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed after
 * with their writeups and group. Desktop: writeups are ordered by dragging.
 * Watch: `./tools/e2e-demo.sh changes-without-reload`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const mark = (page) => page.evaluate(() => { window.openedOnce = true })
const stillOpen = async (page) => expect(await page.evaluate(() => window.openedOnce), 'the page was not loaded again').toBe(true)

const removeMembers = (actor, names) => () => demo.shell(actor, `${MEMBER_TOOL} remove ${names.join(' ')}`,
  'removes the members and all they left', { result: (o) => o.trim().replace(/\n/g, ', ') })

test('writeup order and forbidden users change in place', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const admin = await demo.actor(browser, 'e2e_admin', '#38495e', { device: 'desktop' })
  const { page } = admin
  const n = Date.now() % 1e5
  const names = ['ann', 'ben', 'cat'].map((who) => `e2e_tmp_${who}${n}`)

  await demo.scenario('changes-without-reload', [admin], async () => {
    const out = await demo.shell(admin,
      `E=$(${MEMBER_TOOL} create ${names[0]} --writeup | grep -o '"e2node":"\\?[0-9]*' | grep -o '[0-9]*$') && ` +
      `${MEMBER_TOOL} create ${names[1]} --writeup --on-e2node $E > /dev/null && ` +
      `${MEMBER_TOOL} create ${names[2]} --writeup --on-e2node $E > /dev/null && echo $E`,
      'makes three members, each with a writeup on the same node', { result: () => 'done' })
    const e2node = out.trim().split('\n').pop()

    await loginAsE2EAdmin(page)
    await page.goto(`/node/${e2node}`)
    const authors = async () => (await page.locator('.e2node-writeups .wu_author .author').allTextContents()).map((t) => t.trim())
    await expect.poll(authors, { timeout: 10000 }).toHaveLength(3)
    const before = await authors()
    const wanted = [before[2], before[0], before[1]]
    await mark(page)

    await demo.step(page, 'opens Editor Tools, then Order & Repair')
    await demo.click(page.getByRole('button', { name: /Editor Tools/ }))
    await demo.click(page.getByRole('button', { name: 'Order & Repair' }))
    const rows = page.locator('.sortable-writeup-item')
    const listed = () => page.locator('.sortable-writeup-author').allTextContents()
    await expect.poll(listed, { timeout: 10000 }).toEqual(before)

    await demo.step(page, `drags ${before[2]} to the top and saves`)
    const [from, to] = [await rows.nth(2).boundingBox(), await rows.nth(0).boundingBox()]
    await page.mouse.move(from.x + 40, from.y + from.height / 2)
    await page.mouse.down()
    await page.mouse.move(to.x + 40, to.y + to.height / 2, { steps: 15 })
    await page.mouse.up()
    await expect.poll(listed, { timeout: 10000 }).toEqual(wanted)
    await page.waitForTimeout(100) // dnd-kit swallows clicks for 50ms after a drop
    await demo.click(page.getByRole('button', { name: 'Save Order' }))
    await expect(page.getByText(/Writeup order updated successfully/)).toBeVisible({ timeout: 10000 })
    expect(await authors(), 'the page behind has it already').toEqual(wanted)

    await page.getByRole('button', { name: 'Close' }).first().click({ timeout: 10000 })
    await demo.step(page, 'the page already has the new order')
    await demo.show(page.locator('.e2node-writeups .wu_author').first())
    await stillOpen(page)

    await page.reload()
    await demo.step(page, 'and keeps it after a reload')
    await expect.poll(authors, { timeout: 10000 }).toEqual(wanted)
    await demo.show(page.locator('.e2node-writeups .wu_author').first())

    await page.goto('/title/Node%20Forbiddance')
    const list = page.locator('.node-forbiddance')
    await expect(list.getByText('Currently Forbidden Users')).toBeVisible({ timeout: 10000 })
    await mark(page)
    await demo.step(page, `on Node Forbiddance, forbids ${names[0]}`)
    await list.getByPlaceholder('Username').fill(names[0])
    await list.getByPlaceholder('Reason for forbiddance').fill('trying this page out')
    await demo.click(list.getByRole('button', { name: 'Forbid User' }))
    const entry = list.locator('li', { hasText: names[0] })
    await expect(entry).toContainText('trying this page out', { timeout: 10000 })
    await expect(list.getByPlaceholder('Username')).toHaveValue('')
    await demo.show(entry)

    await demo.step(page, 'and lets them post again')
    await demo.click(entry.getByText('unforbid', { exact: true }))
    await expect(entry).toHaveCount(0, { timeout: 10000 })
    await demo.show(list)
    await stillOpen(page)
  }, { cleanup: removeMembers(admin, names) })
})

test('leaving a usergroup shows on its page at once', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const n = Date.now() % 1e5
  const [boss, ann] = ['own', 'ann'].map((who) => `e2e_tmp_${who}${n}`)
  const group = `Walking club ${n}`
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = member

  await demo.scenario('leaving-a-usergroup', [member], async () => {
    const out = await demo.shell(member,
      `${MEMBER_TOOL} create ${boss} --new-usergroup "${group}" && ${MEMBER_TOOL} create ${ann} --usergroup "${group}"`,
      `makes "${group}" and a member of it`, { result: () => 'done' })
    const id = JSON.parse(out.trim().split('\n')[0]).usergroup
    await loginAs(page, ann, 'blah')
    await page.goto(`/node/${id}`)
    const list = page.locator('.usergroup-member-list')
    await expect(list).toContainText(ann, { timeout: 10000 })
    await mark(page)

    await demo.step(page, `leaves ${group}`)
    await demo.click(page.getByRole('button', { name: 'Leave Group' }))
    await demo.click(page.getByRole('dialog').getByRole('button', { name: 'Leave Group' }))
    await expect(page.getByRole('button', { name: 'Leave Group' })).toHaveCount(0, { timeout: 10000 })
    await expect(list).not.toContainText(ann)
    await expect(list).toContainText(boss)
    await demo.step(page, "the page no longer lists them")
    await demo.show(list)
    await stillOpen(page)

    await page.reload()
    await expect(list).toContainText(boss, { timeout: 10000 })
    await expect(list, 'nor after a reload').not.toContainText(ann)
  }, { cleanup: removeMembers(member, [boss, ann]) })
})
