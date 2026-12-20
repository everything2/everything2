const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Softlinks come from the links a member follows, and only those.
 *
 * A member follows a link in a writeup on e2node A to B: B and A are softlinked. Then they type
 * the address of C and reload it: C gets no softlink to A. From the writeup's own page they follow
 * a link to D: D is softlinked to A, the writeup's e2node.
 *
 * User: a throwaway e2e_tmp_* member made and removed by tools/e2e-member.pl (pw "blah"), with
 * a writeup on A; B, C and D are e2nodes made for the run, removed with the member.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('softlinks come only from the links a member follows', async ({ browser }) => {
  const member = await demo.actor(browser, 'a member', '#38495e')
  const { page } = member
  const n = Date.now() % 1e5
  const name = `e2e_tmp_soft${n}`
  const titles = { B: `Softlink bee ${n}`, C: `Softlink sea ${n}`, D: `Softlink dee ${n}` }
  let made
  const ids = {}

  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`,
    'removes the test member and everything they made', { result: (o) => o.trim() })

  const softlinks = () => page.locator('#softlinks')
  const softlinkTo = (title) => page.locator('#softlinks a', { hasText: title })

  await demo.scenario('softlinks', [member], async () => {
    const out = await demo.shell(member, `${MEMBER_TOOL} create ${name} --writeup`,
      'makes a member with a writeup on e2node A', { result: () => '1 member' })
    made = JSON.parse(out.trim().split('\n')[0])
    made.title = `${name} writes`
    const planted = await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${name}", "user"); my @ids;` +
      ` for my $t ("${titles.B}", "${titles.C}", "${titles.D}") { push @ids, $DB->insertNode($t, "e2node", $u, {}, 1) }` +
      ` my $w = $DB->getNodeById(${made.writeup}, "force"); $w->{doctext} = "<p>Read [${titles.B}] or [${titles.D}].</p>";` +
      ` $DB->updateNode($w, -1, undef, 1); print join(",", @ids)'`,
      'makes e2nodes B, C and D, and links B and D from the writeup', { result: (o) => `e2nodes ${o.trim()}` })
    ;[ids.B, ids.C, ids.D] = planted.trim().split(',').map(Number)

    await loginAs(page, name, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    // 1. Following a link from A to B softlinks them.
    await demo.step(page, 'opens e2node A and follows the link to B in its writeup')
    await page.goto(`/node/${made.e2node}`)
    await demo.click(page.locator(`#writeup_${made.writeup} a`, { hasText: titles.B }))
    await expect(page).toHaveTitle(new RegExp(titles.B), { timeout: 10000 })
    await expect(softlinkTo(made.title), 'B is softlinked to A').toBeVisible({ timeout: 10000 })
    await demo.show(softlinks())

    // 2. Reaching C some other way doesn't.
    await demo.step(page, 'types the address of C, then reloads it')
    await page.goto(`/node/${ids.C}`)
    await page.reload()
    await expect(page).toHaveTitle(new RegExp(titles.C), { timeout: 10000 })
    await expect(page.locator('#mainbody'), 'C has loaded').toBeVisible()
    await expect(softlinkTo(made.title), 'C has no softlink to A').toHaveCount(0)
    await demo.show(page.locator('#mainbody'))

    // 3. A link followed from the writeup's own page softlinks from its e2node.
    await demo.step(page, "opens the writeup's own page and follows the link to D")
    await page.goto(`/node/${made.writeup}`)
    await demo.click(page.locator(`#writeup_${made.writeup} a`, { hasText: titles.D }))
    await expect(page).toHaveTitle(new RegExp(titles.D), { timeout: 10000 })
    await expect(softlinkTo(made.title), "D is softlinked to A, the writeup's e2node").toBeVisible({ timeout: 10000 })
    await demo.show(softlinks())
  }, { cleanup })
})
