const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Themes can be read: a member tries four of them in Settings, and in each the nodelet titles and
 * the front page's headings stand out from what's behind them. Every theme, on more
 * pages: `node tools/theme-contrast.js`.
 *
 * User: a throwaway e2e_tmp_* member made and removed by tools/e2e-member.pl (pw "blah").
 * Watch: `./tools/e2e-demo.sh readable-themes`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const THEMES = ['Bare Understatement', 'e2gle', 'jukka emulation', 'mikoyan25 flipped']

// The text's contrast with the first background color behind it
const contrast = (locator) => locator.evaluate((el) => {
  const rgb = (c) => { const m = c.match(/[\d.]+/g).map(Number); return m[3] === 0 ? null : m }
  const lum = (c) => c.slice(0, 3).map((v) => v / 255).map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4))
    .reduce((sum, v, i) => sum + v * [0.2126, 0.7152, 0.0722][i], 0)
  let bg = null
  for (let p = el; p && !bg; p = p.parentElement) bg = rgb(getComputedStyle(p).backgroundColor)
  const [a, b] = [lum(rgb(getComputedStyle(el).color)), lum(bg || [255, 255, 255])].sort((x, y) => y - x)
  return (a + 0.05) / (b + 0.05)
})

test('a member can read the site in the themes they try', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const member = await demo.actor(browser, 'a member', '#38495e')
  const { page } = member
  const name = `e2e_tmp_rt${Date.now() % 1e6}`
  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the test member', { result: (o) => o.trim() })

  await demo.scenario('readable-themes', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a member', { result: () => '1 member' })
    await loginAs(page, name, 'blah')
    for (const title of THEMES) {
      await page.goto('/node/superdoc/Settings#advanced')
      const selector = page.locator('#settings-theme-selector')
      await selector.waitFor({ timeout: 15000 })
      await demo.step(page, `chooses "${title}" and saves`)
      await selector.selectOption({ label: title })
      await demo.click(page.getByRole('button', { name: 'Save Changes' }).first())
      const saved = page.locator('.settings-status-success').first()
      await expect(saved).toBeVisible({ timeout: 10000 })
      await demo.step(page, `reads the front page in "${title}"`)
      await page.goto('/')
      const nodelet = page.locator('#sidebar h2.nodelet_title').first()
      await nodelet.waitFor({ timeout: 15000 })
      const heading = page.locator('.new-writeups-card-header').first()
      // jukka's nodelet titles are its author's own tan on brown
      for (const [what, locator, least] of [['nodelet titles', nodelet, title.startsWith('jukka') ? 2.5 : 4.5], ['the New Writeups heading', heading, 4.5]]) {
        await expect(locator).toBeVisible({ timeout: 10000 })
        expect(await contrast(locator), `${title}: ${what}`).toBeGreaterThan(least)
        await demo.show(locator)
      }
    }
  }, { cleanup })
})
