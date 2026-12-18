/**
 * E2E: a new email address is confirmed from that address before it's stored (#4908).
 *
 * A member changes their email in Settings and confirms with their password. The account keeps
 * its address and Settings says a link went to the new one. The member opens that email (dev keeps
 * outgoing mail in a spool; fixtures/email.js reads it on a TEST HARNESS card) and follows the
 * link signed out, the way a phone's mail app would: they sign in, land back on Settings, and the
 * address is now the new one. The old address got a notice. Following the same link again does
 * nothing.
 *
 * Uses a fresh account (made with tools/test-signup.pl), removed at the end.
 * Watch: `./tools/e2e-demo.sh email-change-confirm`.
 */
const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { sentEmail } = require('./fixtures/email')
const { activeAccount } = require('./fixtures/signup')

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('a member confirms a new email address from that address', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const uname = `e2c${Date.now().toString(36)}` // usernames max out at 20 characters
  const pass = 'confirmme123'
  const oldAddress = `${uname}@test.example.com` // what tools/test-signup.pl gives it
  const newAddress = `${uname}.moved@new-home.example.org`
  const member = await demo.actor(browser, `${uname} (a member)`, '#38495e')
  const { page } = member

  const cleanup = async () => {
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${uname}", "user") or exit; ` +
      `local $Everything::HTML::USER = $DB->getNode("root", "user"); $DB->nukeNode($u, -1, 1); print "removed"'`,
      `removes the test account ${uname}`, { result: (o) => o.trim() || 'nothing to remove' })
  }

  const emailField = page.locator('input[name="email"]')
  const currently = () => emailField.locator('xpath=..').locator('.settings-current-value')
  const waiting = page.locator('.email-pending-notice')
  const outcome = page.locator('.email-confirm-result')

  await demo.scenario('email-change-confirm', [member], async () => {
    await activeAccount(browser, member, uname, pass)
    await loginAs(page, uname, pass)
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'opens Settings and changes their email address')
    await page.goto('/title/Settings#profile')
    await expect(currently()).toHaveText(`Currently: ${oldAddress}`, { timeout: 10000 })
    await emailField.fill(newAddress)
    await demo.show(emailField)
    await demo.click(page.getByRole('button', { name: /save changes/i }))
    await page.locator('#current-password-modal-input').fill(pass)
    await demo.click(page.getByRole('button', { name: /^confirm$/i }))

    await expect(waiting).toContainText(`we sent a link to ${newAddress}`, { timeout: 10000 })
    await expect(currently()).toHaveText(`Currently: ${oldAddress}`)
    await expect(emailField).toHaveValue(oldAddress)
    await demo.step(page, 'Settings: the link went to the new address; the account keeps the old one')
    await demo.show(waiting)

    const mail = await sentEmail(member, newAddress)
    expect(mail.subject).toBe('Confirm your new Everything2 email address')
    expect(mail.link).toContain('/title/Settings?confirm_email=')

    await demo.step(page, 'follows the link on another device, signed out')
    await page.context().clearCookies()
    await page.goto(mail.link)
    const loginPage = page.locator('.login-page')
    await expect(loginPage).toBeVisible({ timeout: 10000 })
    await demo.show(loginPage)
    await demo.step(page, 'signs in')
    const form = loginPage.locator('form')
    await form.locator('input[autocomplete="username"]').fill(uname)
    await form.locator('input[type="password"]').fill(pass)
    await demo.click(form.locator('button[type="submit"]'))

    await expect(outcome).toHaveText(`Your email address is now ${newAddress}.`, { timeout: 15000 })
    await expect(currently()).toHaveText(`Currently: ${newAddress}`)
    await expect(waiting).toHaveCount(0)
    expect(page.url()).not.toContain('confirm_email')
    await demo.step(page, 'back on Settings: the new address is confirmed')
    await demo.show(outcome)

    const notice = await sentEmail(member, oldAddress)
    expect(notice.subject).toBe('Your Everything2 email address was changed')

    await demo.step(page, 'reloads Settings')
    await page.reload()
    await expect(currently()).toHaveText(`Currently: ${newAddress}`, { timeout: 10000 })
    await expect(waiting).toHaveCount(0)
    await demo.show(currently())

    await demo.step(page, 'follows the same link again')
    await page.goto(mail.link)
    await expect(outcome).toContainText('There is no email change waiting', { timeout: 10000 })
    await expect(currently()).toHaveText(`Currently: ${newAddress}`)
    await demo.show(outcome)
  }, { cleanup })
})
