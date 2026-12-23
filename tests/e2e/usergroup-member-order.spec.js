const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Editing a usergroup's members from its own page: the order you're arranging survives adding
 * someone, and the page behind follows what you save.
 *
 * The group's owner opens Manage, drags the last member up a place, then adds another member
 * before saving. The new order is still there, they save it, and the page shows it without a reload
 * and after one.
 *
 * Users: throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed after with the group.
 * Desktop: members are reordered by dragging with a mouse.
 * Watch: `./tools/e2e-demo.sh usergroup-member-order`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test("a group's owner reorders and adds members in one go", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const owner = await demo.actor(browser, "the group's owner", '#2f6f8f', { device: 'desktop' })
  const { page } = owner
  const n = Date.now() % 1e5
  const [boss, ann, ben, cat] = ['own', 'ann', 'ben', 'cat'].map((who) => `e2e_tmp_${who}${n}`)
  const group = `Reading circle ${n}`

  const cleanup = () => demo.shell(owner, `${MEMBER_TOOL} remove ${ann} ${ben} ${cat} ${boss}`,
    'removes the members and the group', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('usergroup-member-order', [owner], async () => {
    const out = await demo.shell(owner,
      `${MEMBER_TOOL} create ${boss} --new-usergroup "${group}" && ${MEMBER_TOOL} create ${ann} --usergroup "${group}" && ` +
      `${MEMBER_TOOL} create ${ben} --usergroup "${group}" && ${MEMBER_TOOL} create ${cat}`,
      `makes "${group}" with its owner and two members, and one more person to add`, { result: () => 'done' })
    const id = JSON.parse(out.trim().split('\n')[0]).usergroup
    await demo.shell(owner,
      `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e 'initEverything("everything"); ` +
      `$DB->setNodeParam($DB->getNodeById(${id}, "force"), "usergroup_owner", $DB->getNode("${boss}", "user")->{node_id}); print "ok"'`,
      `puts ${boss} in charge of it`, { result: (o) => o.trim() })

    await loginAs(page, boss, 'blah')
    await page.goto(`/node/${id}`)
    await demo.step(page, `opens ${group} and clicks Manage`)
    await demo.click(page.getByRole('button', { name: 'Manage' }))
    const modal = page.locator('.usergroup-editor__modal')
    const rows = modal.locator('[draggable="true"]')
    const order = async () => (await rows.allTextContents()).map((t) => (t.match(/e2e_tmp_(own|ann|ben|cat)/) || [])[1])
    await expect.poll(order, { timeout: 10000 }).toEqual(['own', 'ann', 'ben'])

    await demo.step(page, `drags ${ben} above ${ann}`)
    await rows.nth(2).dragTo(rows.nth(1))
    await expect.poll(order).toEqual(['own', 'ben', 'ann'])
    await demo.show(rows.nth(1))

    await demo.step(page, `before saving, adds ${cat}`)
    await modal.getByPlaceholder('Search for users or usergroups...').fill(cat)
    await demo.click(modal.locator('.usergroup-editor__search-result', { hasText: cat }))
    await expect.poll(order, { message: 'the new order is kept', timeout: 10000 }).toEqual(['own', 'ben', 'ann', 'cat'])
    await demo.show(rows.nth(1))

    await demo.step(page, 'saves the order')
    await demo.click(modal.getByRole('button', { name: /save order/i }))
    await expect(modal.getByText('Order saved')).toBeVisible({ timeout: 10000 })
    await demo.click(modal.locator('.usergroup-editor__close-button'))

    const onPage = async () => (await page.locator('.usergroup-member-list a').allTextContents())
      .map((t) => (t.match(/e2e_tmp_(ann|ben|cat)/) || [])[1]).filter(Boolean)
    await expect.poll(onPage, { message: 'the page behind has it already', timeout: 10000 }).toEqual(['ben', 'ann', 'cat'])
    await demo.step(page, 'the page already shows the new order')
    await demo.show(page.locator('.usergroup-member-list'))
    await page.reload()
    await expect.poll(onPage, { message: 'and it was saved', timeout: 10000 }).toEqual(['ben', 'ann', 'cat'])
    await demo.step(page, 'and still does after a reload')
    await demo.show(page.locator('.usergroup-member-list'))
  }, { cleanup })
})
