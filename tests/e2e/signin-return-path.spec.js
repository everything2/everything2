const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { openSignInForm } = require('./fixtures/auth')

/**
 * Signing in brings you back (#4895). A guest who opens a page that needs a signed-in member goes
 * to the login page, and signing in takes them to the page they asked for:
 *   - Message Inbox, signing in with the login page's own form;
 *   - Noding Speedometer with ?speedyuser=root, signing in with the sidebar Sign In nodelet (desktop)
 *     or the header's sign-in modal (phone) -- the query string comes back too;
 *   - a wrong password on the login page's own form shows the error and keeps ?return=, so the
 *     next, correct try still lands back on the page (query string and all);
 *   - a login link whose return path points at another site lands on the front page instead.
 *
 * Read-only: e2e_user (pw "test123") only signs in and views pages, so it can run beside any spec.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const USER = 'e2e_user'
const PASS = 'test123'

test('signing in brings you back to the page you asked for', async ({ browser }) => {
  const visitor = await demo.actor(browser, `a guest, then ${USER}`, '#38495e')
  const { page } = visitor
  const loginPage = page.locator('.login-page')
  const heading = page.locator('h1').first()

  const signOut = async () => {
    await page.context().clearCookies()
    await demo.note(visitor, 'signs out', 'clears the session cookie')
  }
  const signInOnLoginPage = async () => {
    const form = loginPage.locator('form')
    await form.locator('input[autocomplete="username"]').fill(USER)
    await form.locator('input[type="password"]').fill(PASS)
    await demo.click(form.locator('button[type="submit"]'))
  }

  await demo.scenario('signin-return-path', [visitor], async () => {
    // ---- the login page's own form ----
    await demo.step(page, 'a guest opens Message Inbox')
    await page.goto('/title/Message%20Inbox')
    await expect(page).toHaveURL(/\/node\/superdoc\/login\?return=\/title\/Message%2520Inbox$/, { timeout: 10000 })
    await expect(loginPage).toContainText('Sign in to see that page.', { timeout: 10000 })
    await demo.show(loginPage)

    await demo.step(page, `signs in as ${USER} on the login page`)
    await signInOnLoginPage()
    await expect(page).toHaveURL(/\/title\/Message%20Inbox$/, { timeout: 15000 })
    await expect(heading).toContainText('Message Inbox', { timeout: 10000 })
    expect(await page.evaluate(() => window.e2.user.title)).toBe(USER)
    await demo.show(heading)

    // ---- the sidebar nodelet (desktop) or the header's sign-in modal (phone) ----
    await signOut()
    await demo.step(page, "opens root's Noding Speedometer as a guest")
    await page.goto('/title/Noding%20speedometer?speedyuser=root')
    await expect(page).toHaveURL(/login\?return=\/title\/Noding%2520speedometer%3Fspeedyuser%3Droot$/, { timeout: 10000 })
    await expect(loginPage).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'signs in with the sidebar (or, on a phone, the header) sign-in form')
    const { form, userField, passField } = await openSignInForm(page)
    await userField.fill(USER)
    await passField.fill(PASS)
    await demo.click(form.locator('button[type="submit"]').first())
    await expect(page).toHaveURL(/\/title\/Noding%20speedometer\?speedyuser=root$/, { timeout: 15000 })
    const speedyuser = page.locator('.noding-speedometer__input').first()
    await expect(speedyuser).toHaveValue('root', { timeout: 10000 })
    await demo.show(page.locator('.noding-speedometer__form'))

    // ---- a wrong password on the login page's own form keeps the return path ----
    await signOut()
    await demo.step(page, "opens genericdev's Noding Speedometer as a guest")
    await page.goto('/title/Noding%20speedometer?speedyuser=genericdev')
    const returnUrl = /login\?return=\/title\/Noding%2520speedometer%3Fspeedyuser%3Dgenericdev$/
    await expect(page).toHaveURL(returnUrl, { timeout: 10000 })
    await expect(loginPage).toContainText('Sign in to see that page.', { timeout: 10000 })

    await demo.step(page, 'types the wrong password on the login page')
    const pageForm = loginPage.locator('form')
    await pageForm.locator('input[autocomplete="username"]').fill(USER)
    await pageForm.locator('input[type="password"]').fill(`${PASS}-wrong`)
    await demo.click(pageForm.locator('button[type="submit"]'))
    const loginError = pageForm.locator('.login-error')
    await expect(loginError).toContainText('Invalid username or password', { timeout: 10000 })
    await expect(page).toHaveURL(returnUrl)
    expect(await page.evaluate(() => window.e2.user.guest)).toBeTruthy()
    await demo.show(loginError)

    await demo.step(page, 'tries again with the right password')
    await signInOnLoginPage()
    await expect(page).toHaveURL(/\/title\/Noding%20speedometer\?speedyuser=genericdev$/, { timeout: 15000 })
    await expect(speedyuser).toHaveValue('genericdev', { timeout: 10000 })
    await demo.show(page.locator('.noding-speedometer__form'))

    // ---- a return path that leaves the site ----
    await signOut()
    await demo.step(page, 'opens a login link whose return path points at another site')
    await page.goto('/node/superdoc/login?return=%2F%2Fexample.com%2Fx')
    await expect(loginPage).toContainText('Welcome to Everything2', { timeout: 10000 })
    await demo.show(loginPage)

    await demo.step(page, 'signs in: lands on the front page, still on this site')
    await signInOnLoginPage()
    await page.waitForFunction(() => window.e2 && window.e2.user && window.e2.user.guest === false, null, { timeout: 15000 })
    const url = new URL(page.url())
    expect(url.host).toBe(new URL(test.info().project.use.baseURL || page.url()).host)
    expect(url.pathname).toBe('/')
    await demo.show(page.locator('#mainbody'))
  })
})
