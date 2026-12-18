const { test, expect } = require('@playwright/test')
const { execSync } = require('child_process')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member's email change shows up for admins on the Security Monitor (#4907).
 *
 * The member changes their email in Settings (confirming with their current password); the new
 * address now waits for its emailed link (#4908), and the request is logged. An admin then opens
 * the Security Monitor: "Email changes" lists it, with the old and new domains and not the
 * address itself. (email-change-confirm.spec.js follows the link.) An editor, who can see the rest of the Security Monitor, isn't shown
 * the category (checked in a browser that isn't recorded, shown as a harness card).
 *
 * Users: normaluser26 (pw "blah"; other specs only message it or read its writeups), root (pw
 * "blah"), genericeditor (pw "blah"). Cleanup drops the waiting change, puts normaluser26's
 * address back and deletes the log entries this run wrote.
 * Watch: `./tools/e2e-demo.sh email-change-log`.
 */
const MEMBER = 'normaluser26'
const MYSQL = 'docker exec e2devdb mysql -u root -pblah everything -N -e'

test("an admin sees a member's email change on the Security Monitor", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, `${MEMBER} (member)`, '#38495e')
  const admin = await demo.actor(browser, 'root (admin)', '#2f6f8f')
  const stamp = `${Date.now() % 1e6}`
  const domain = `n${stamp}.example.org`
  const address = `nu26.${stamp}@${domain}` // user.email holds 40 characters
  const sql = (q) => execSync(`${MYSQL} "${q}" 2>/dev/null`).toString().trim()
  const memberId = sql(`SELECT node_id FROM node WHERE title='${MEMBER}' AND type_nodetype=15`)
  const original = sql(`SELECT IFNULL(email,'') FROM user WHERE user_id=${memberId}`)
  const maxBefore = sql('SELECT COALESCE(MAX(seclog_id),0) FROM seclog')

  const cleanup = async () => {
    // Drop the waiting change (as the member) and put the original address back (as the admin),
    // both through the API, then drop this run's entries
    await member.page.request.post('/api/user/cancel_email_change').catch(() => {})
    await admin.page.request.post('/api/user/edit', { data: { node_id: Number(memberId), email: original } }).catch(() => {})
    sql(`DELETE FROM seclog WHERE seclog_id > ${maxBefore} AND seclog_event = 40 AND seclog_subject = ${memberId}`)
  }

  await demo.scenario('email-change-log', [member, admin], async () => {
    await Promise.all([loginAs(member.page, MEMBER, 'blah'), loginAs(admin.page, 'root', 'blah')])
    await Promise.all([member.page.goto('/'), admin.page.goto('/')]) // warm workers

    await demo.step(member.page, 'opens Settings > Profile and enters a new email')
    await member.page.goto('/title/Settings#profile')
    const email = member.page.locator('input[name="email"]')
    await email.waitFor({ timeout: 15000 })
    await email.fill(address)
    await demo.click(member.page.getByRole('button', { name: /save changes/i }))
    await demo.step(member.page, 'confirms with their current password')
    await member.page.locator('#current-password-modal-input').fill('blah')
    await demo.click(member.page.getByRole('button', { name: /^confirm$/i }))
    const waiting = member.page.locator('.email-pending-notice')
    await expect(waiting, 'the new address waits for its link').toContainText(address, { timeout: 10000 })
    await demo.show(waiting)

    await demo.step(admin.page, 'opens the Security Monitor')
    await admin.page.goto('/title/Security%20Monitor')
    const category = admin.page.locator('.security-monitor__category-box a', { hasText: 'Email changes' })
    await expect(category, 'the admin sees an "Email changes" category').toBeVisible({ timeout: 15000 })
    await demo.show(category)
    await demo.step(admin.page, 'opens Email changes')
    await demo.click(category)
    const row = admin.page.locator('.security-monitor__log-table tr', { hasText: domain }).first()
    await expect(row, "the member's change is listed with the new domain").toBeVisible({ timeout: 15000 })
    await expect(row).toContainText(MEMBER)
    await expect(row).toContainText('Email change requested')
    await expect(row, 'but not the address itself').not.toContainText(address)
    await demo.show(row)

    // An editor sees the Security Monitor, but not this category
    const editorContext = await browser.newContext()
    try {
      const editor = await editorContext.newPage()
      await loginAs(editor, 'genericeditor', 'blah')
      await editor.goto('/title/Security%20Monitor')
      await expect(editor.locator('.security-monitor__category-box').first(), 'the editor can open the page').toBeVisible({ timeout: 15000 })
      const shown = await editor.locator('.security-monitor__category-box a', { hasText: 'Email changes' }).count()
      await demo.note([member, admin], 'genericeditor (an editor) opens the Security Monitor',
        `In a browser that isn't recorded: ${shown === 0 ? 'no "Email changes" category' : 'Email changes IS listed'}`)
      expect(shown, 'an editor is not shown email changes').toBe(0)
    } finally {
      await editorContext.close()
    }
  }, { cleanup })
})
