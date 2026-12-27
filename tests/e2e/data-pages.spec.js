const { test, expect } = require('@playwright/test')
const { loginAs, loginAsE2EEditor, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Pages that ask for their data once they're open: opening Go Outside still takes you out of the room
 * you're in, and Drafts for Review still shows the notes only to editors.
 *
 * Users: normaluser14, who goes into a room and out again, and e2e_editor and e2e_admin, who only look.
 * Watch: `./tools/e2e-demo.sh data-pages` (E2E_DEMO_DEVICE=mobile too).
 */
test.describe('pages that ask for their data', () => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const wait = { timeout: 15000 }

  test('a member goes into a room, and outside again', async ({ browser }) => {
    const member = await demo.actor(browser, 'normaluser14 (a member)', '#38495e')
    const { page } = member
    const room = page.locator('.otherusers-room-select')

    await demo.scenario('data-pages-go-outside', [member], async () => {
      await loginAs(page, 'normaluser14', 'blah')
      await page.goto('/title/Drafts%20for%20Review')
      await expect(room).toBeVisible(wait)

      await demo.step(page, 'goes into a room from the sidebar')
      const [inside] = (await room.locator('option').evaluateAll((options) => options.map((o) => o.value))).filter((value) => value !== '0')
      const moved = page.waitForResponse('**/api/chatroom/change_room')
      await room.selectOption(inside)
      expect((await (await moved).json()).success).toBeTruthy()
      await page.reload()
      await expect(room).toHaveValue(inside, wait)
      await demo.show(room)

      await demo.step(page, 'opens Go Outside: the page says so, and the sidebar shows it')
      await page.goto('/title/Go%20Outside')
      await expect(page.getByText('You step outside. You see many noders here.')).toBeVisible(wait)
      await demo.show(page.locator('.go-outside'))
      await expect(room).toHaveValue('0')
      await demo.show(room)

      await demo.step(page, 'and is still outside on the next page')
      await page.goto('/title/Drafts%20for%20Review')
      await expect(room).toHaveValue('0', wait)
      await demo.show(room)
    })
  })

  test('drafts waiting for a review, for a member and for an editor', async ({ browser }) => {
    const member = await demo.actor(browser, 'normaluser14 (a member)', '#38495e')
    const editor = await demo.actor(browser, 'e2e_editor (an editor)', '#507898')
    const rows = ({ page }) => page.locator('.drafts-for-review tbody tr')

    await demo.scenario('data-pages-drafts', [member, editor], async () => {
      await loginAs(member.page, 'normaluser14', 'blah')
      await loginAsE2EEditor(editor.page)

      await demo.step(member.page, 'sees what waits for a review')
      await member.page.goto('/title/Drafts%20for%20Review')
      await expect(rows(member).first()).toBeVisible(wait)
      await expect(member.page.locator('.drafts-for-review')).not.toContainText('Notes')
      await demo.show(rows(member).first())

      await demo.step(editor.page, 'sees the same drafts, and a column for the notes on each')
      await editor.page.goto('/title/Drafts%20for%20Review')
      await expect(rows(editor).first()).toBeVisible(wait)
      await expect(editor.page.locator('.drafts-for-review')).toContainText('Notes')
      await demo.show(rows(editor).first())
    })
  })

  test('an admin opens each of the admin tools', async ({ page }) => {
    await loginAsE2EAdmin(page)
    for (const [title, shown] of [
      ['Create Node', 'input[name="node"]'],
      ['Nodetype Changer', 'button:has-text("Get Data")'],
      ['IP Blacklist', 'text=Blacklisted IPs'],
      ['Mass IP Blacklister', 'text=Blacklisted IPs'],
      ['Node Forbiddance', 'text=Currently Forbidden Users'],
      ['Usergroup Message Archive Manager', '.ug-archive__stats'],
      ['Usergroup Attendance Monitor', 'text=Total inactive users'],
      ['Users with Infravision', 'text=infravision enabled'],
      ['GP Optouts', 'text=opted out'],
      ['New User Images', 'text=pending image'],
      ['Klaproth Van Lines', 'textarea'],
      ['Viewvars', 'text=Showing variables for: e2e_admin'],
      ['What does what', 'h2:has-text("restricted_superdoc"), h3:has-text("restricted_superdoc")'],
      ['Recent Users', 'text=within the last 24 hours'],
      ['Recalculated Users', 'text=found']
    ]) {
      await page.goto(`/title/${encodeURIComponent(title)}`)
      await expect(page.locator(shown).first(), title).toBeVisible(wait)
    }
  })
})
