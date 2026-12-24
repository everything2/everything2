const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The search box starts with the title of the e2node a member just came from (#4030), which is
 * handy for softlinking: one press of Enter takes them back, and softlinks the other way.
 *
 * A member follows a link in a writeup on e2node A to B. B's search box says A. Clicking the box
 * selects the title, so typing replaces it; left alone, Enter searches for it and lands on A, whose
 * box says B. Reaching B by its address instead gives an empty box.
 *
 * User: a throwaway e2e_tmp_* member made and removed by tools/e2e-member.pl (pw "blah"), with a
 * writeup on A. B is an e2node made for the run, removed with the member.
 * Watch: `./tools/e2e-demo.sh search-box-last-node` (E2E_DEMO_DEVICE=mobile too).
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('the search box starts with the e2node the member came from', async ({ browser }) => {
  const member = await demo.actor(browser, 'a member', '#38495e')
  const { page } = member
  const n = Date.now() % 1e5
  const name = `e2e_tmp_sbox${n}`
  const titleA = `${name} writes`
  const titleB = `Search box bee ${n}`

  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`,
    'removes the test member and everything they made', { result: (o) => o.trim() })
  const box = page.locator('#node_search')
  const selected = () => box.evaluate((el) => el.value.slice(el.selectionStart, el.selectionEnd))

  await demo.scenario('search-box-last-node', [member], async () => {
    const out = await demo.shell(member, `${MEMBER_TOOL} create ${name} --writeup`,
      'makes a member with a writeup on e2node A', { result: () => '1 member' })
    const made = JSON.parse(out.trim().split('\n')[0])
    const nodeB = (await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${name}", "user");` +
      ` my $id = $DB->insertNode("${titleB}", "e2node", $u, {}, 1);` +
      ` my $w = $DB->getNodeById(${made.writeup}, "force"); $w->{doctext} = "<p>Read [${titleB}].</p>";` +
      ` $DB->updateNode($w, -1, undef, 1); print $id'`,
      'makes e2node B, and links it from the writeup on A', { result: (o) => `e2node ${o.trim()}` })).trim()

    await loginAs(page, name, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    await demo.step(page, 'opens e2node A by its address: the search box is empty')
    await page.goto(`/node/${made.e2node}`)
    const link = page.locator(`#writeup_${made.writeup} a`, { hasText: titleB })
    await expect(link).toBeVisible({ timeout: 10000 })
    await expect(box).toHaveValue('')
    await demo.show(box)

    await demo.step(page, 'follows the link to B')
    await demo.click(link)
    await expect(page).toHaveTitle(new RegExp(titleB), { timeout: 10000 })
    await expect(box, "B's search box says where they came from").toHaveValue(titleA)
    await demo.show(box)

    await demo.step(page, 'clicks the box: the title is selected, so typing replaces it')
    await box.click()
    expect(await selected()).toBe(titleA)
    await demo.show(box)
    await page.keyboard.type('zz', { delay: demo.DEMO ? 150 : 0 })
    await expect(box).toHaveValue('zz')
    await demo.show(box)

    await demo.step(page, 'back on A, follows the link again, and just presses Enter in the box')
    await page.goto(`/node/${made.e2node}`)
    await demo.click(link)
    await expect(box).toHaveValue(titleA, { timeout: 10000 })
    await box.press('Enter')
    await expect(page, 'the search goes back to A').toHaveTitle(new RegExp(titleA), { timeout: 10000 })
    await expect(page.locator('#softlinks a', { hasText: titleB }), 'A is softlinked to B').toBeVisible({ timeout: 10000 })
    await expect(box, "and A's box says B").toHaveValue(titleB)
    await demo.show(box)
    await demo.show(page.locator('#softlinks'))

    await demo.step(page, 'a minute later, types the address of B: nothing in the box')
    await demo.shell(member, `docker exec e2devdb mysql -uroot -pblah everything -e "UPDATE softlink_creation SET create_time = create_time - INTERVAL 1 MINUTE WHERE creater_user_id = ${made.id}" 2>/dev/null`,
      'moves the test member\'s visits back a minute')
    await page.goto(`/node/${nodeB}`)
    await expect(page).toHaveTitle(new RegExp(titleB), { timeout: 10000 })
    await expect(box).toHaveValue('')
    await demo.show(box)
  }, { cleanup })
})
