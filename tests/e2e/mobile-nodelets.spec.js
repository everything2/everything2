const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Nodelets on a phone (#4871). Phones hide the sidebar; "Your nodelets" in the bottom bar's
 * Discover drawer opens the member's nodelets as a drawer. The ones the bottom bar already covers
 * (chat, other users, messages, notifications) stay out of it. A stopgap until nodelets give way
 * to phone-native views.
 *
 * Always runs as a phone. Read-only: e2e_user (pw "test123") only views pages; no spec changes
 * e2e_user's nodelets, which include Vitals, Epicenter, ReadThis and Current User Poll, plus
 * Chatterbox, Other Users, Messages and Notifications.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const USER = 'e2e_user'
const PASS = 'test123'

test('a member opens their nodelets on a phone', async ({ browser }) => {
  const member = await demo.actor(browser, `${USER} on a phone`, '#38495e', { device: 'mobile' })
  const { page } = member
  const drawer = page.locator('#sidebar.sidebar--mobile-drawer')
  const openDrawer = async () => {
    await demo.click(page.locator('.mobile-bottom-nav').getByRole('button', { name: 'Discover' }))
    await demo.click(page.locator('.discover-menu').getByRole('link', { name: 'Your nodelets' }))
    await expect(drawer).toBeVisible({ timeout: 10000 })
  }

  await demo.scenario('mobile-nodelets', [member], async () => {
    await demo.step(page, `signs in as ${USER}`)
    await loginAs(page, USER, PASS)
    await page.goto('/')
    await expect(page.locator('#sidebar')).toBeHidden()

    await demo.step(page, 'opens Discover in the bottom bar and taps "Your nodelets"')
    await openDrawer()
    await expect(drawer.getByRole('heading', { name: 'Nodelets' })).toBeVisible()
    for (const id of ['vitals', 'epicenter', 'readthis', 'current_user_poll']) {
      await expect(drawer.locator(`#${id}`)).toBeVisible({ timeout: 10000 })
    }
    // The bottom bar already has these
    for (const id of ['chatterbox', 'other_users', 'messages', 'notifications']) {
      await expect(drawer.locator(`#${id}`)).toBeHidden()
    }
    // It fits the phone: no sideways overflow
    const box = await drawer.boundingBox()
    expect(box.x).toBeGreaterThanOrEqual(0)
    expect(box.x + box.width).toBeLessThanOrEqual(page.viewportSize().width + 1)
    await demo.show(drawer.locator('#epicenter'))

    await demo.step(page, 'scrolls down the drawer')
    const settingsLink = drawer.getByRole('link', { name: 'Choose your nodelets' })
    await settingsLink.scrollIntoViewIfNeeded()
    await expect(settingsLink).toBeInViewport()
    await demo.show(drawer.locator('#current_user_poll'))

    await demo.step(page, 'closes the drawer')
    await demo.click(drawer.getByRole('button', { name: 'Close nodelets' }))
    await expect(page.locator('#sidebar')).toBeHidden()
    await expect(page.locator('.mobile-bottom-nav')).toBeVisible()

    await demo.step(page, 'opens it again and taps "Choose your nodelets"')
    await openDrawer()
    await demo.click(drawer.getByRole('link', { name: 'Choose your nodelets' }))
    await expect(page).toHaveURL(/Nodelet(%20|\+| )Settings/i, { timeout: 15000 })
    const heading = page.locator('h1').first()
    await expect(heading).toContainText('Nodelet Settings', { timeout: 10000 })
    await expect(page.locator('#sidebar')).toBeHidden()
    await demo.show(heading)
  })
})
