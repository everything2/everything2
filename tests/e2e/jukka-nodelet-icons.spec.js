const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The jukka emulation themes show their nodelet icons (#4019): each of the seven nodelets that has
 * one shows it at the left of its bar, beside the open/close arrow and clear of the title.
 *
 * Users: a throwaway e2e_tmp_* member per theme made and removed by tools/e2e-member.pl (pw "blah").
 * Watch: `./tools/e2e-demo.sh jukka-nodelet-icons` (E2E_DEMO_DEVICE=mobile too).
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const THEMES = { 'jukka emulation': 1855548, 'dim jukka emulation': 1997697 }
// nodelet: [its node, its image]; phones have the chatterbox and other users in the bottom bar
const ICONS = {
  epicenter: [262, 'epicenter.gif'],
  new_writeups: [263, 'newwriteups.gif'],
  vitals: [165437, 'vitals.gif'],
  readthis: [1157024, 'readthis.gif'],
  everything_developer: [836984, 'everything_developer.gif'],
  chatterbox: [170070, 'chatterbox.gif'],
  other_users: [91, 'otherusers.gif'],
}
const ON_BOTTOM_BAR = ['chatterbox', 'other_users']

for (const [theme, stylesheet] of Object.entries(THEMES)) {
  test(`${theme} shows its nodelet icons`, async ({ browser }) => {
    const member = await demo.actor(browser, `a member using ${theme}`, '#38495e')
    const { page } = member
    const phone = member.device === 'mobile'
    const name = `e2e_tmp_jk${stylesheet % 100}${Date.now() % 1e5}`
    const nodelets = Object.values(ICONS).map(([id]) => id).join(',')

    const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`,
      'removes the test member', { result: (o) => o.trim() })

    await demo.scenario(`${theme.replace(/ /g, '-')}-nodelet-icons`, [member], async () => {
      await demo.shell(member,
        `${MEMBER_TOOL} create ${name} --usergroup edev --var userstyle=${stylesheet} --var nodelets=${nodelets}`,
        `makes a member who uses ${theme}`, { result: () => '1 member' })
      await loginAs(page, name, 'blah')

      const images = []
      page.on('response', (r) => { if (/\/static\/\w+\.gif/.test(r.url())) images.push([r.url().replace(/.*\/|\?.*/g, ''), r.status()]) })
      await page.goto('/')
      if (phone) {
        await demo.step(page, 'opens "Your nodelets" from Discover')
        await demo.click(page.locator('.mobile-bottom-nav').getByRole('button', { name: 'Discover' }))
        await demo.click(page.locator('.discover-menu').getByRole('link', { name: 'Your nodelets' }))
      }
      await demo.step(page, 'the nodelets have their icons')
      for (const [id, [, image]] of Object.entries(ICONS)) {
        if (phone && ON_BOTTOM_BAR.includes(id)) continue
        const bar = page.locator(`#${id} h2.nodelet_title`)
        await expect(bar).toBeVisible({ timeout: 10000 })
        await bar.scrollIntoViewIfNeeded()
        await expect.poll(() => images.find(([file]) => file === image), { message: `${image} loads` }).toEqual([image, 200])
        const m = await bar.evaluate((el) => {
          const icon = getComputedStyle(el, '::before')
          const range = document.createRange()
          range.selectNodeContents(el)
          return {
            image: icon.backgroundImage.replace(/.*\/|["')]/g, ''),
            iconRight: parseFloat(icon.left) + parseFloat(icon.width),
            iconBottom: icon.bottom,
            titleLeft: range.getBoundingClientRect().left - el.getBoundingClientRect().left,
            barHeight: el.getBoundingClientRect().height,
          }
        })
        expect(m.image, `${id} shows its icon`).toBe(image)
        expect(m.iconBottom, `${id}: the icon stands on the bar's lower edge`).toBe('0px')
        expect(m.titleLeft, `${id}: the title starts after the icon`).toBeGreaterThanOrEqual(m.iconRight)
        expect(m.barHeight, `${id}: the bar is at least as tall as the image's own bar`).toBeGreaterThanOrEqual(20)
        await demo.show(bar, 700)
      }

      await demo.step(page, 'a nodelet still folds away when its bar is clicked')
      const bar = page.locator('#vitals h2.nodelet_title')
      const height = () => page.locator('#vitals .Collapsible__contentOuter').evaluate((el) => el.getBoundingClientRect().height)
      expect(await height()).toBeGreaterThan(50)
      await demo.click(bar)
      await expect.poll(height, { message: 'folds to nothing' }).toBe(0)
      await demo.show(bar)
    }, { cleanup })
  })
}
