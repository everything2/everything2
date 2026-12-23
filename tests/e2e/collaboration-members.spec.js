const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Collaboration members (#4631). An admin adds a member to a collaboration from its edit page;
 * the member, who isn't staff, can then open it and save an edit, and the admin sees the edit.
 * A member who isn't on the list still can't open it.
 *
 * Users: e2e_admin (pw "test123") owns and manages the collaboration; normaluser16 is added as a
 * member; normaluser17 (unrecorded) is the non-member check (pw "blah"). The collaboration is
 * created for the run through the node API and deleted afterwards.
 * Watch: `./tools/e2e-demo.sh collaboration-members`.
 */
test('a member added to a collaboration can open and edit it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const admin = await demo.actor(browser, 'e2e_admin (manages it)', '#38495e')
  const member = await demo.actor(browser, 'normaluser16 (new member)', '#2f6f8f')
  const outsiderCtx = await browser.newContext()
  const outsider = await outsiderCtx.newPage()
  const stamp = Date.now().toString(36)
  const title = `Shared outline ${stamp}`
  const edit = `A paragraph normaluser16 added, ${stamp}.`
  let collabId

  const cleanup = async () => {
    if (collabId) await admin.page.request.post(`/api/collaborations/${collabId}/action/delete`).catch(() => {})
    await outsiderCtx.close()
  }

  await demo.scenario('collaboration-members', [admin, member], async () => {
    await Promise.all([
      loginAs(admin.page, 'e2e_admin', 'test123'),
      loginAs(member.page, 'normaluser16', 'blah'),
      loginAs(outsider, 'normaluser17', 'blah'),
    ])

    const created = await (await admin.page.request.post('/api/node/create',
      { data: { type: 'collaboration', title } })).json()
    collabId = created.node_id
    expect(collabId, 'e2e_admin creates the collaboration').toBeTruthy()
    await demo.note([admin, member], `e2e_admin created "${title}"`, 'Through the node API, for this run.')

    // Before: normaluser16 isn't a member, so the collaboration is closed to them
    await demo.step(member.page, 'opens the collaboration before being added')
    await member.page.goto(`/node/${collabId}`)
    const denied = member.page.locator('#mainbody', { hasText: "You don't have access to that node." })
    await expect(denied).toBeVisible({ timeout: 10000 })
    await expect(member.page.locator('h1.page-header__title')).toHaveText('Permission Denied')
    await demo.show(denied)

    // e2e_admin adds normaluser16 from the edit page
    await demo.step(admin.page, 'adds normaluser16 on the edit page')
    await admin.page.goto(`/node/${collabId}?displaytype=useredit`)
    const members = admin.page.locator('.collab-edit__members')
    await expect(members).toBeVisible({ timeout: 10000 })
    await members.locator('.collab-edit__search-input').fill('normaluser16')
    const result = members.locator('.collab-edit__search-result', { hasText: /^normaluser16user$/ })
    await demo.click(result)
    const chip = members.locator('.collab-edit__member-chip', { hasText: 'normaluser16' })
    await expect(chip).toBeVisible({ timeout: 10000 })
    await admin.page.reload()
    await expect(chip, 'the member is still listed after a reload').toBeVisible({ timeout: 10000 })
    await demo.show(members)

    // Opening the edit page locked the collaboration to e2e_admin; unlocking hands it over
    await demo.step(admin.page, 'unlocks it so others can edit')
    await admin.page.goto(`/node/${collabId}`)
    await demo.click(admin.page.locator('.collab__unlock-btn'))
    const unlocked = admin.page.locator('.collab__unlock-message')
    await expect(unlocked).toHaveText('Document unlocked.', { timeout: 10000 })
    await expect(admin.page.locator('.collab__lock-status')).toHaveCount(0)
    await demo.show(unlocked)

    // normaluser16 can now open it and save an edit
    await demo.step(member.page, 'reloads the collaboration: it opens now')
    await member.page.reload()
    const editLink = member.page.locator('a.collab__edit-link')
    await expect(editLink).toBeVisible({ timeout: 10000 })
    await expect(denied).toHaveCount(0)
    await demo.show(member.page.locator('.collab__header'))

    await demo.step(member.page, 'edits it and saves')
    await demo.click(editLink)
    const editor = member.page.locator('.collab-edit .ProseMirror')
    await expect(editor).toBeVisible({ timeout: 10000 })
    await editor.click()
    await member.page.keyboard.type(edit)
    const saved = member.page.waitForResponse((r) => r.url().includes(`/api/collaborations/${collabId}/action/save`))
    await demo.click(member.page.locator('.collab-edit__save-btn'))
    expect((await (await saved).json()).success, 'the save is accepted').toBeTruthy()

    // e2e_admin sees the member's edit
    await demo.step(admin.page, 'opens the collaboration and sees the edit')
    await admin.page.goto(`/node/${collabId}`)
    const content = admin.page.locator('.collab__doctext')
    await expect(content).toContainText(edit, { timeout: 10000 })
    await demo.show(content)

    // Someone who isn't on the list still can't open it
    await outsider.goto(`/node/${collabId}`)
    await expect(outsider.locator('h1.page-header__title')).toHaveText('Permission Denied', { timeout: 10000 })
    await expect(outsider.locator('body')).not.toContainText(edit)
    await demo.note([admin, member], 'normaluser17, not a member, opens it', 'Still "Permission Denied", and the text isn\'t shown.')
  }, { cleanup })
})
