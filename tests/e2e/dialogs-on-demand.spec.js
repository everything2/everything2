const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * The dialogs most people never open are downloaded when someone opens one. They open as before, only once are
 * they downloaded, and a download that fails can be tried again. A phone has its own three behind the bottom bar.
 *
 * Watch it: `./tools/e2e-demo.sh dialogs-on-demand` (add E2E_DEMO_DEVICE=mobile for the phone's)
 */
test('a dialog comes when it is opened', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const editor = await demo.actor(browser, 'e2e_editor', '#38495e')
  const { page } = editor
  const scripts = []
  page.on('request', (r) => { if (/\/react\/.*\.js/.test(r.url())) scripts.push(r.url()) })
  const dialog = page.getByRole('dialog')
  const close = async () => {
    await page.keyboard.press('Escape')
    await expect(dialog).toHaveCount(0)
  }
  // Opens it, and says how many files that took
  const opening = async (button, sees) => {
    scripts.length = 0
    await demo.click(button)
    await expect(dialog).toContainText(sees, { timeout: 10000 })
    await demo.show(dialog)
    return scripts.length
  }

  await demo.scenario('dialogs-on-demand', [editor], async () => {
    await loginAsE2EEditor(page)
    await demo.step(page, 'opens the writeup "tomato"')
    await page.goto('/title/tomato')
    const phoneBar = page.locator('.mobile-bottom-nav')
    const phone = await phoneBar.isVisible()

    const tools = page.getByTitle('Admin tools').locator('visible=true').first()
    await expect(tools).toBeVisible({ timeout: 15000 })
    await page.waitForLoadState('networkidle')

    await demo.step(page, 'opens the writeup tools, but the connection drops')
    await page.route('**/react/**/*.js', (route) => route.abort())
    await page.route('**/react/*.js', (route) => route.abort())
    await opening(tools, "That didn't open")
    await page.unroute('**/react/**/*.js')
    await page.unroute('**/react/*.js')
    await demo.step(page, 'tries again')
    await opening(page.getByRole('button', { name: 'Try again' }), 'Writeup Tools')
    await close()

    await demo.step(page, 'opens them a second time')
    expect(await opening(tools, 'Writeup Tools'), 'nothing is downloaded again').toBe(0)
    await close()

    await demo.step(page, 'writes to the author')
    const message = page.getByTitle(/^(Message|Send feedback to) /).locator('visible=true').first()
    await opening(message, 'Message')   // the sidebar's Messages may have brought it already
    await expect(page.locator('#message-modal-compose-textarea')).toBeEditable()
    await close()

    await demo.step(page, 'opens the e2node tools')
    await opening(page.getByTitle('Open editor tools for this node').locator('visible=true').first(), /Editor Tools|Repair|Firmlink/i)
    await close()

    if (!phone) return
    for (const [name, sees] of [['Inbox', 'Messages'], ['Chat', 'Chat'], ['Notify', 'Notifications']]) {
      await demo.step(page, `taps ${name}`)
      expect(await opening(phoneBar.getByRole('button', { name: new RegExp(name) }), sees), `${name} comes now`).toBeGreaterThan(0)
      await close()
    }
  })
})
