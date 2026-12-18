/**
 * E2E: a long email address is kept whole (#4914).
 *
 * user.email held 40 characters, and prod cut longer addresses off without a word: the welcome
 * email went to the address as typed, so the member activated fine, but every email after that
 * went to the cut-off address. Now:
 *   1. a new person signs up with a 64-character address and activates from the welcome email;
 *   2. Settings shows their whole address;
 *   3. they change it to another long address and confirm with their password; the new address
 *      gets a link (#4908), and after following it Settings shows the whole new address.
 *
 * Uses a fresh account, removed at the end. Watch: `./tools/e2e-demo.sh long-email-address`.
 */
const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { sentEmail } = require('./fixtures/email')
const { signUpThroughForm, activateWith } = require('./fixtures/signup')

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

// A valid address of exactly `len` characters
const addressOf = (len, local, domain) => `${local}${'x'.repeat(len - local.length - domain.length - 1)}@${domain}`

test('a long email address is kept whole at sign up and in Settings', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const uname = `e2l${Date.now().toString(36)}` // usernames max out at 20 characters
  const pass = 'longmail123'
  const first = addressOf(64, `${uname}.first.`, 'longer-mail.example.com')
  const second = addressOf(80, `${uname}.second.`, 'even-longer-mail.example.org')
  const member = await demo.actor(browser, `${uname} (new member)`, '#38495e')
  const { page } = member

  const cleanup = async () => {
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${uname}", "user") or exit; ` +
      `local $Everything::HTML::USER = $DB->getNode("root", "user"); $DB->nukeNode($u, -1, 1); print "removed"'`,
      `removes the test account ${uname}`, { result: (o) => o.trim() || 'nothing to remove' })
  }

  // Settings' "Currently:" line under the email field: what the server has stored
  const currently = () => page.locator('input[name="email"]').locator('xpath=..').locator('.settings-current-value')

  await demo.scenario('long-email-address', [member], async () => {
    expect(first.length).toBe(64)
    await signUpThroughForm(member, uname, pass, first)

    const mail = await sentEmail(member, uname)
    expect(mail.to).toContain(first)
    await activateWith(member, mail.link, pass, uname)

    await demo.step(page, 'opens Settings: the whole address is on file')
    await page.goto('/title/Settings#profile')
    await expect(currently()).toHaveText(`Currently: ${first}`, { timeout: 10000 })
    await demo.show(currently())

    expect(second.length).toBe(80)
    await demo.step(page, 'changes it to an 80-character address')
    const email = page.locator('input[name="email"]')
    await email.fill(second)
    await demo.show(email)
    await demo.click(page.getByRole('button', { name: /save changes/i }))
    await page.locator('#current-password-modal-input').fill(pass)
    await demo.click(page.getByRole('button', { name: /^confirm$/i }))
    const waiting = page.locator('.email-pending-notice')
    await expect(waiting).toContainText(second, { timeout: 10000 })
    await demo.show(waiting)

    const confirm = await sentEmail(member, second)
    expect(confirm.link).toContain('confirm_email=')
    await demo.step(page, 'follows the link sent to the new address')
    await page.goto(confirm.link)
    await expect(page.locator('.email-confirm-result')).toHaveText(`Your email address is now ${second}.`, { timeout: 10000 })

    await demo.step(page, 'reloads Settings: the whole new address is on file')
    await page.reload()
    await expect(currently()).toHaveText(`Currently: ${second}`, { timeout: 10000 })
    await demo.show(currently())
  }, { cleanup })
})
