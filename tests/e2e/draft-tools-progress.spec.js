const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { answerDialog } = require('./fixtures/dialog')
const { loginAs } = require('./fixtures/auth')

/**
 * Draft and writeup tools show that they're working (#3903): the button turns to a wheel and waits,
 * a refusal is shown and gives the button back, and success carries on as before.
 *
 *   - Writeup Tools (the gear on a writeup): Hide is refused once, then works; Remove works.
 *   - Draft Tools (the gear on the removed draft): Republish works.
 *   - Node Toolset on the writeup's e2node: Delete Node is refused, and the dialog stays with the reason.
 *   - The draft's own page: Delete is refused once, then works.
 *
 * The requests are the real ones, held for a moment so the wheel can be seen; the refusals are
 * answered by the test.
 *
 * Users: two throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed afterwards: one
 * with a writeup, and an admin with the Master Control nodelet.
 * Watch: `./tools/e2e-demo.sh draft-tools-progress`.
 */
test.setTimeout(demo.DEMO ? 240000 : 90000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const MASTER_CONTROL = 1687135
const HOLD = demo.DEMO ? 4000 : 700

test('draft and writeup tools show a wheel, then the result or the reason', async ({ browser }) => {
  const admin = await demo.actor(browser, 'an admin', '#38495e')
  const { page } = admin
  const n = Date.now() % 1e5
  const names = { author: `e2e_tmp_prau${n}`, admin: `e2e_tmp_prad${n}` }
  let ownDraft

  const cleanup = async () => {
    await page.unrouteAll({ behavior: 'ignoreErrors' }).catch(() => {})
    if (ownDraft) await page.request.delete(`/api/drafts/${ownDraft}`).catch(() => {})
    await demo.shell(admin, `${MEMBER_TOOL} remove ${names.author} ${names.admin}`,
      'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })
  }

  // Hold the next request to this address, then answer it with `refusal` or let it through
  const holdNext = (url, refusal) => page.route(url, async (route) => {
    await new Promise((resolve) => setTimeout(resolve, HOLD))
    if (refusal) await route.fulfill({ json: { success: 0, error: refusal } })
    else await route.continue()
  }, { times: 1 })

  // While it waits: disabled, saying so, with a wheel that turns
  const expectBusy = async (button) => {
    await expect(button).toBeDisabled({ timeout: 5000 })
    const wheel = button.locator('.fa-spin')
    await expect(wheel).toBeVisible()
    expect(await wheel.evaluate((el) => el.getAnimations().map((a) => `${a.animationName} ${a.playState}`)))
      .toEqual(['e2-spin running'])
    await demo.show(button, 900)
  }

  await demo.scenario('draft-tools-progress', [admin], async () => {
    const out = await demo.shell(admin,
      `${MEMBER_TOOL} create ${names.author} --writeup && ` +
      `${MEMBER_TOOL} create ${names.admin} --usergroup gods --var nodelets=${MASTER_CONTROL}`,
      'makes a member with a writeup, and an admin', { result: () => '2 members' })
    const made = JSON.parse(out.trim().split('\n')[0])
    await loginAs(page, names.admin, 'blah')

    // 1. Writeup Tools
    await demo.step(page, 'opens Writeup Tools and hides the writeup; the first try is refused')
    await page.goto(`/node/${made.e2node}`)
    await demo.click(page.locator(`#writeup_${made.writeup}`).getByTitle('Admin tools'))
    const tools = page.locator('.modal-compact')
    const status = tools.locator('.modal-compact__status')
    const hide = tools.locator('.modal-compact__action-btn', { hasText: /hid/i }).first()
    await holdNext(/\/api\/hidewriteups\//, 'Please try that again')
    await hide.click()
    await expect(tools.getByRole('button', { name: 'Insure writeup' }), 'the others wait').toBeDisabled()
    await expectBusy(hide)
    await expect(status).toHaveText('Please try that again', { timeout: 10000 })
    await expect(hide).toBeEnabled()
    await expect(hide).toHaveText('Hide writeup')
    await demo.show(status)

    await demo.step(page, 'tries again: it works')
    await holdNext(/\/api\/hidewriteups\//)
    await hide.click()
    await expectBusy(hide)
    await expect(status).toHaveText('Writeup hidden', { timeout: 10000 })
    await expect(hide).toHaveText('Unhide writeup')
    await demo.show(status)

    await demo.step(page, 'removes the writeup')
    await tools.getByPlaceholder('Reason for removal').fill('A test')
    const remove = tools.locator('.modal-compact__action-btn--danger')
    await holdNext(/\/api\/admin\/writeup\/\d+\/remove$/)
    // It says so for a second before the page reloads, so look on every frame, from the start
    const said = page.waitForFunction(
      () => document.querySelector('.modal-compact__status')?.textContent.trim() === 'Writeup removed', null, { timeout: 15000 })
    await remove.click()
    await expectBusy(remove)
    await said
    await expect(remove, 'busy until the page reloads').toBeDisabled()
    await expect(page.locator(`#writeup_${made.writeup}`)).toHaveCount(0, { timeout: 15000 })

    // 2. Draft Tools
    await demo.step(page, 'opens the removed draft and republishes it from Draft Tools')
    await page.goto(`/node/${made.writeup}`)
    await demo.click(page.getByTitle('Draft tools'))
    const republish = tools.locator('.modal-compact__action-btn', { hasText: /republish/i })
    await expect(republish).toBeEnabled({ timeout: 10000 })
    await holdNext(/\/api\/drafts\/\d+\/republish$/)
    await republish.click()
    await expectBusy(republish)
    await expect(status).toHaveText('Writeup republished successfully', { timeout: 10000 })
    await page.waitForURL(/\/title\//, { timeout: 15000 })
    await expect(page.locator(`#writeup_${made.writeup}`), 'it is back').toBeVisible({ timeout: 15000 })

    // 3. Node Toolset, on the e2node it is back on
    const toolset = page.locator('.node-toolset__grid')
    await demo.step(page, 'deletes the e2node from the Node Toolset; it is refused')
    await demo.click(toolset.getByRole('button', { name: 'Delete Node' }))
    const dialog = page.getByRole('dialog', { name: 'Confirm Node Deletion' })
    const nuke = dialog.locator('.node-toolset__modal-action--delete')
    await page.route(/\/api\/nodes\/\d+\/action\/delete$/, async (route) => {
      await new Promise((resolve) => setTimeout(resolve, HOLD))
      await route.fulfill({ status: 403, body: '' })
    }, { times: 1 })
    await nuke.click()
    await expectBusy(nuke)
    const reason = dialog.locator('.node-toolset__error')
    await expect(reason, 'the dialog stays, with the reason').toHaveText('Failed to delete node', { timeout: 10000 })
    await expect(nuke).toBeEnabled()
    await demo.show(reason)
    await dialog.getByRole('button', { name: 'Cancel' }).click()

    // 4. The admin's own draft
    ownDraft = (await (await page.request.post('/api/drafts',
      { data: { title: `Progress draft ${n}`, doctext: '<p>A few words.</p>' } })).json()).draft.node_id
    await page.goto(`/node/${ownDraft}`)
    await demo.step(page, 'deletes a draft from its own page; the first try is refused')
    const del = page.locator('.draft-page__toolbar .e2-action-chip', { hasText: /delet/i })
    await holdNext(new RegExp(`/api/drafts/${ownDraft}$`), 'Please try that again')
    await demo.click(del)
    await answerDialog(page, 'Delete Draft', 'Delete')
    await expectBusy(del)
    const error = page.locator('.draft-page__error')
    await expect(error).toContainText('Please try that again', { timeout: 10000 })
    await expect(del).toBeEnabled()
    await demo.show(error)

    await demo.step(page, 'tries again: the draft is deleted')
    await holdNext(new RegExp(`/api/drafts/${ownDraft}$`))
    await del.click()
    await answerDialog(page, 'Delete Draft', 'Delete')
    await expectBusy(del)
    await expect(page.locator('h1').first()).toHaveText('Drafts', { timeout: 15000 })
    ownDraft = null
    await demo.show(page.locator('h1').first())
  }, { cleanup })
})
