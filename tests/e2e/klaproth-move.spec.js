const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAsE2EAdmin } = require('./fixtures/auth')

/**
 * Klaproth Van Lines moves a member's writeups to other e2nodes.
 *
 * e2e_admin gives it a member's name, a writeup ID and a destination, checks what it's about to
 * do, and clicks "Do it!". The writeup is on the new e2node, in its place by date (it's older than
 * the one already there, so it goes first), and gone from the old one.
 *
 * Users: e2e_admin, and two throwaway e2e_tmp_* members (tools/e2e-member.pl).
 * Watch: `./tools/e2e-demo.sh klaproth-move` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e`

test("Klaproth Van Lines moves a member's writeup", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin', '#38495e')
  const { page } = admin
  const n = Date.now() % 1e5
  const names = [`e2e_tmp_kva${n}`, `e2e_tmp_kvb${n}`]

  const cleanup = () => demo.shell(admin, `${MEMBER_TOOL} remove ${names.join(' ')}`,
    'removes the test members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('klaproth-move', [admin], async () => {
    const out = await demo.shell(admin, names.map((name) => `${MEMBER_TOOL} create ${name} --writeup`).join(' && '),
      'makes two members, each with a writeup on an e2node of its own', { result: (o) => `${o.trim().split('\n').length} members` })
    const [mover, other] = out.trim().split('\n').map((l) => JSON.parse(l))
    const destination = (await demo.shell(admin,
      `${PERL} 'initEverything("everything"); $DB->sqlUpdate("writeup", { publishtime => "2004-05-06 07:08:09" }, "writeup_id=${mover.writeup}"); ` +
      `print $DB->getNodeById(${other.e2node})->{title}'`,
      "dates the first one 2004, so it's the older of the two", { result: (o) => o.trim() })).trim()

    await loginAsE2EAdmin(page)
    await demo.step(page, 'opens Klaproth Van Lines and fills in the move')
    await page.goto('/title/Klaproth%20Van%20Lines')
    await page.getByPlaceholder('Enter username').fill(names[0])
    await page.getByPlaceholder('One writeup ID per line').fill(String(mover.writeup))
    await page.getByPlaceholder('One e2node title per line').fill(destination)
    await demo.show(page.locator('.klaproth-van-lines form'))
    await demo.click(page.locator('.klaproth-van-lines form button[type="submit"]'))

    const go = page.getByRole('button', { name: 'Do it!' })
    await expect(go, 'it found the member, the writeup and the destination').toBeVisible({ timeout: 10000 })
    await expect(page.locator('.klaproth-van-lines')).toContainText(destination)
    await demo.show(page.locator('.klaproth-van-lines'))
    await demo.step(page, 'clicks "Do it!"')
    const moved = page.waitForResponse((r) => r.url().includes('/api/writeup_reparent/reparent'), { timeout: 10000 })
    await demo.click(go)
    expect((await (await moved).json()).success, 'the move is done').toBeTruthy()

    await demo.step(page, 'opens the new e2node')
    await page.goto(`/node/${other.e2node}`)
    const articles = page.locator('article[id^="writeup_"]')
    await expect(articles, 'both writeups are there').toHaveCount(2, { timeout: 10000 })
    expect(await articles.evaluateAll((els) => els.map((el) => el.id)), 'the older one first')
      .toEqual([`writeup_${mover.writeup}`, `writeup_${other.writeup}`])
    await demo.show(articles.first())

    await demo.step(page, 'the old e2node is empty')
    await page.goto(`/node/${mover.e2node}`)
    await expect(page.locator('h1').first()).toBeVisible({ timeout: 10000 })
    await expect(articles).toHaveCount(0)
    await demo.show(page.locator('h1').first())
  }, { cleanup })
})
