const { test, expect } = require('@playwright/test')
const { loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An admin adds a domain to "known spam domains", and sign ups from it are refused (#4909).
 *
 * The setting page used to refuse any key with a dot in it, so no domain could be added to the
 * list. The admin adds a made-up domain on the setting's page; a visitor then fills in the Sign
 * up form with an address at that domain and is turned away. The domain is taken out again
 * afterwards.
 *
 * Users: e2e_admin (pw "test123") and a visitor who isn't signed in.
 * Watch: `./tools/e2e-demo.sh spam-domain-setting`.
 */
const SETTING = '/node/setting/known%20spam%20domains'

test('a domain added to known spam domains stops sign ups from it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin (admin)', '#38495e')
  const visitor = await demo.actor(browser, 'a visitor signing up', '#2f6f8f')
  const stamp = `${Date.now().toString(36)}${Math.floor(Math.random() * 1e4)}`
  const domain = `casino${stamp}.example.net`
  const uname = `sd${stamp}`.slice(0, 20)
  let settingId

  const cleanup = async () => {
    if (settingId) {
      await admin.page.request.post(`/api/nodevars/${settingId}/delete`, { data: { key: domain } }).catch(() => {})
    }
  }

  await demo.scenario('spam-domain-setting', [admin, visitor], async () => {
    await loginAsE2EAdmin(admin.page)
    await Promise.all([admin.page.goto('/'), visitor.page.goto('/')]) // warm workers

    await demo.step(admin.page, 'opens the "known spam domains" setting')
    await admin.page.goto(SETTING)
    const nodeId = admin.page.locator('.setting__stat-line', { hasText: 'Node ID:' })
    await expect(nodeId).toBeVisible({ timeout: 15000 })
    settingId = (await nodeId.textContent()).replace(/\D/g, '')

    await demo.step(admin.page, 'clicks Edit')
    await demo.click(admin.page.locator('.setting__edit-button'))
    await demo.step(admin.page, `adds ${domain}`)
    await admin.page.getByPlaceholder('Key').fill(domain)
    await admin.page.getByPlaceholder('Value').fill('1')
    await demo.click(admin.page.getByRole('button', { name: 'Add', exact: true }))
    const status = admin.page.locator('.setting__status-box')
    await expect(status, 'the domain is accepted as a key').toContainText('Added successfully', { timeout: 10000 })
    await expect(admin.page.getByText(domain, { exact: true }), 'and listed').toBeVisible()
    await demo.show(admin.page.getByText(domain, { exact: true }))

    await demo.step(visitor.page, `signs up with an address at ${domain}`)
    await visitor.page.goto('/node/superdoc/Sign+up')
    const form = visitor.page.locator('form').filter({ has: visitor.page.locator('button.signup__submit') })
    await form.locator('input[type="text"]').first().fill(uname)
    await form.locator('input[type="password"]').nth(0).fill('spamdomain123')
    await form.locator('input[type="password"]').nth(1).fill('spamdomain123')
    await form.locator('input[type="email"]').nth(0).fill(`${uname}@${domain}`)
    await form.locator('input[type="email"]').nth(1).fill(`${uname}@${domain}`)
    const submit = form.locator('button.signup__submit')
    await expect(submit, 'the form is ready to send').toBeEnabled({ timeout: 10000 })
    await demo.show(form)
    const [resp] = await Promise.all([
      visitor.page.waitForResponse((r) => r.url().includes('/api/signup') && r.request().method() === 'POST'),
      demo.click(submit),
    ])
    expect((await resp.json()).error, 'the sign up is refused for its domain').toBe('email_spam')
    const refused = visitor.page.locator('.signup__server-error')
    await expect(refused, 'and the visitor is told').toContainText('Sign up rejected', { timeout: 10000 })
    await expect(visitor.page.locator('.signup__success-title')).toHaveCount(0)
    await demo.show(refused)

    const check = await (await visitor.page.request.get(`/api/user/available/${uname}`)).json()
    expect(check.available, 'no account was made').toBe(1)
  }, { cleanup })
})
