const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A long section in a nodelet is shown whole (#2988). ReadThis's Cool Writeups used to be cut off
 * partway through a title once it was taller than 300px, which it is in a theme with larger type.
 *
 * User: a throwaway e2e_tmp_* member with the Pamphleteer theme, made and removed by
 * tools/e2e-member.pl (pw "blah").
 * Watch: `./tools/e2e-demo.sh readthis-long-section` (E2E_DEMO_DEVICE=mobile too).
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PAMPHLETEER = 2029380
const READTHIS = 1157024

test('ReadThis shows all of a long Cool Writeups list', async ({ browser }) => {
  const member = await demo.actor(browser, 'a member using Pamphleteer', '#38495e')
  const { page } = member
  const name = `e2e_tmp_rtn${Date.now() % 1e5}`
  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the test member', { result: (o) => o.trim() })

  await demo.scenario('readthis-long-section', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name} --var userstyle=${PAMPHLETEER} --var nodelets=${READTHIS}`,
      'makes a member who uses Pamphleteer', { result: () => '1 member' })
    await loginAs(page, name, 'blah')
    await page.goto('/')
    if (member.device === 'mobile') {
      await demo.click(page.locator('.mobile-bottom-nav').getByRole('button', { name: 'Discover' }))
      await demo.click(page.locator('.discover-menu').getByRole('link', { name: 'Your nodelets' }))
    }
    const section = page.locator('#rtnsection_cwu')
    const titles = section.locator('li')
    await expect(titles.first()).toBeVisible({ timeout: 10000 })
    // The seed titles are short; make them as long as real ones
    await titles.locator('a').evaluateAll((links) => links.forEach((a) => { a.textContent += ' and what became of it in the years that followed' }))
    const measure = () => page.evaluate(() => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const content = document.querySelector('#rtnsection_cwu .sectioncontent')
      return {
        height: content.clientHeight,
        contentBottom: content.getBoundingClientRect().bottom,
        footBottom: box('#rtnsection_cwu .nodeletfoot').bottom,
        nextTop: box('#rtnsection_edc .sectionheading').top,
      }
    })

    await demo.step(page, 'Cool Writeups is long, and all of it is there')
    const open = await measure()
    expect(open.height, 'longer than the old limit').toBeGreaterThan(300)
    expect(open.footBottom, 'the last line is inside the section').toBeLessThanOrEqual(open.contentBottom + 1)
    expect(open.nextTop, 'and the next section starts below it').toBeGreaterThanOrEqual(open.footBottom - 1)
    await demo.show(titles.first())
    await demo.show(titles.last())
    await demo.show(section.locator('.nodeletfoot'))

    await demo.step(page, 'folds it away, and opens it again')
    const toggle = section.locator('.nodelet-section__toggle')
    await demo.click(toggle)
    await expect.poll(async () => (await measure()).height, 'folds to nothing').toBe(0)
    await demo.show(section.locator('.sectionheading'))
    await demo.click(toggle)
    await expect.poll(async () => (await measure()).height, 'opens to its full height').toBeGreaterThanOrEqual(Math.round(open.height) - 1)
    await demo.show(titles.last())
  }, { cleanup })
})
