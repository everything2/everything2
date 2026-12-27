const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')

/**
 * Sign up says what's wrong when the reCAPTCHA check is blocked, and a hiccup in the username
 * check doesn't keep anyone out.
 *
 * Someone with an ad blocker fills in the form: the name check fails to answer, and they can go on;
 * pressing Create Account tells them reCAPTCHA couldn't load and what to allow. Nothing is sent.
 *
 * Dev has no reCAPTCHA, so the harness turns it on for this page only, and plays the ad blocker by
 * refusing Google's script and the username check. No account is made.
 * Watch: `./tools/e2e-demo.sh signup-check-blocked` (E2E_DEMO_DEVICE=mobile too).
 */
test('sign up explains a blocked reCAPTCHA', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const visitor = await demo.actor(browser, 'someone with an ad blocker', '#38495e')
  const { page } = visitor
  const name = `e2nb${Date.now().toString(36)}`

  await demo.scenario('signup-check-blocked', [visitor], async () => {
    await page.route(/google\.com\/recaptcha|gstatic\.com/, (route) => route.abort())
    await page.route(/\/api\/user\/available\//, (route) => route.abort())
    await page.route(/Sign(\+|%20)up$/i, async (route) => {
      const answer = await route.fetch()
      await route.fulfill({ response: answer, body: (await answer.text()).replace(/("recaptcha":\{[^}]*"enabled":)(0|false)/, '$1true') })
    })
    let sent = 0
    page.on('request', (r) => { if (r.method() === 'POST' && /\/api\/signup$/.test(r.url())) sent += 1 })
    await page.goto('/')
    await demo.note(visitor, 'turns reCAPTCHA on for this page, then blocks it', 'Dev has none. Google’s script and the username check are refused, as an ad blocker or a bad connection would.')

    await demo.step(page, 'opens Sign up and picks a name')
    await page.goto('/node/superdoc/Sign+up')
    const form = page.locator('form').filter({ has: page.locator('button.signup__submit') })
    await form.locator('input[type="text"]').first().fill(name)
    const unsure = form.getByText(/Couldn't check this name just now/)
    await expect(unsure, 'the form says the name could not be checked').toBeVisible({ timeout: 10000 })
    await demo.show(unsure)

    await demo.step(page, 'fills in the rest and presses the button')
    for (const i of [0, 1]) await form.locator('input[type="password"]').nth(i).fill('newmember123')
    for (const i of [0, 1]) await form.locator('input[type="email"]').nth(i).fill(`${name}@test.example.com`)
    const submit = form.locator('button.signup__submit')
    await expect(submit, 'they are not held up by the name check').toBeEnabled({ timeout: 10000 })
    await demo.click(submit)
    const why = page.getByText(/reCAPTCHA check couldn't load/)
    await expect(why, 'the page says what is wrong and what to do').toContainText('allow google.com and gstatic.com', { timeout: 10000 })
    await demo.show(why)
    expect(sent, 'nothing was sent').toBe(0)
  })
})
