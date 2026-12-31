const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor, loginAsRoot } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor adds someone to a usergroup and removes them, and Security Monitor says so.
 *
 * Watch it: `./tools/e2e-demo.sh usergroup-members-log`
 */
test('who is added to a usergroup is in Security Monitor', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const editor = await demo.actor(browser, 'e2e_editor', '#38495e')
  const { page } = editor
  const adminCtx = await browser.newContext()
  const admin = await adminCtx.newPage()
  const title = `Tea drinkers ${Date.now()}`
  let group = null

  await demo.scenario('usergroup-members-log', [editor], async () => {
    await loginAsRoot(admin)
    const made = await admin.request.post('/api/usergroups/create', { data: { title, doctext: 'For tea.' } })
    group = (await made.json()).node_id
    expect(group).toBeTruthy()

    await loginAsE2EEditor(page)
    await demo.note(editor, 'An admin makes a usergroup', title)
    await demo.step(page, 'opens the usergroup in Simple Usergroup Editor')
    await page.goto(`/title/Simple+Usergroup+Editor?for_usergroup=${group}`)
    const names = page.locator('.simple-usergroup-editor__textarea')
    await expect(names).toBeVisible({ timeout: 15000 })
    await demo.step(page, 'adds e2e_user')
    await names.fill('e2e_user')
    await demo.click(page.locator('.simple-usergroup-editor__button'))
    const member = page.locator('.simple-usergroup-editor__member-table tr', { hasText: 'e2e_user' })
    await expect(member).toHaveCount(1, { timeout: 10000 })
    await demo.show(member)

    await demo.step(page, 'removes them again')
    await member.locator('input[type=checkbox]').check()
    await demo.click(page.locator('.simple-usergroup-editor__button'))
    await expect(member).toHaveCount(0, { timeout: 10000 })

    await demo.step(page, 'opens Security Monitor, "Usergroup members"')
    await page.goto('/title/Security+Monitor')
    await demo.click(page.locator('.security-monitor__category-table').getByRole('link', { name: 'Usergroup members' }))
    const entries = page.locator('.security-monitor__log-table tr', { hasText: title })
    await expect(entries).toHaveCount(2, { timeout: 10000 })
    for (const what of ['added to', 'removed from']) {
      const entry = entries.filter({ hasText: `${what} ${title}` })
      await expect(entry).toContainText('e2e_user')
      await expect(entry).toContainText('e2e_editor')
      await demo.show(entry)
    }
  }, {
    cleanup: async () => {
      if (group) await admin.request.post(`/api/usergroups/${group}/action/delete`)
      await adminCtx.close()
    }
  })
})
