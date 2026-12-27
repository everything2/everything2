const { test, expect } = require('@playwright/test')
const { loginAs, loginAsE2EEditor, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Small tools that ask for their data once they're open. The User Relations page lists who is in
 * chanops now, rather than who was when it was written.
 *
 * Users: e2e_editor, e2e_chanop, e2e_admin and normaluser14, who only look.
 * Watch: `./tools/e2e-demo.sh small-tools` (E2E_DEMO_DEVICE=mobile too).
 */
test.describe('small tools', () => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const wait = { timeout: 15000 }

  test('an editor sees who the chanops are', async ({ browser }) => {
    const editor = await demo.actor(browser, 'e2e_editor (an editor)', '#507898')
    const { page } = editor

    await demo.scenario('small-tools-user-relations', [editor], async () => {
      await loginAsE2EEditor(page)
      await demo.step(page, 'opens the User Relations page')
      await page.goto('/title/Everything2%20User%20Relations%3A%20e2contact%20and%20chanops')
      const intro = page.getByText('The present members of chanops are:')
      await expect(intro).toBeVisible(wait)
      await demo.show(intro)

      await demo.step(page, 'the list is the group as it is today')
      const list = intro.locator('xpath=following-sibling::ul[1]')
      await expect(list.getByRole('link', { name: 'e2e_chanop' })).toBeVisible()
      await expect(list).not.toContainText('riverrun')
      await demo.show(list)

      await demo.step(page, 'and each name goes to their page')
      await list.getByRole('link', { name: 'e2e_chanop' }).click()
      await expect(page.locator('h1')).toContainText('e2e_chanop', wait)
      await demo.show(page.locator('h1'))
    })
  })

  // [page, what shows once its data is there, or that it has none for them]
  const opens = async (page, pages) => {
    for (const [title, shown] of pages) {
      await page.goto(`/title/${encodeURIComponent(title)}`)
      await expect(page.locator(shown).first(), title).toBeVisible(wait)
      await expect(page.getByText('Loading...', { exact: true }), title).toHaveCount(0)
    }
  }

  test('a member opens theirs', async ({ page }) => {
    await loginAs(page, 'normaluser14', 'blah')
    await opens(page, [
      ['Create Room', '.create-room__description, .create-room__error'],
      ['Edit weblog menu', '.edit-weblog-menu__empty-state, .edit-weblog-menu__fieldset'],
      ['Node Tracker', 'text=E2 USER INFO: last update'],
      ['Recalculate XP', 'text=Your XP was earned under the present system.'],
      ['Sanctify user', '.sanctify-user__warning-box, .sanctify-user__form'],
      ['super mailbox', 'text=You are not allowed in here.'],
      ['The Costume Shop', '.costume-shop__message'],
      ['E2 Bouncer', 'text=Permission Denied.'],
    ])
  })

  test('a chanop gets every room in E2 Bouncer', async ({ page }) => {
    await loginAs(page, 'e2e_chanop', 'test123')
    await opens(page, [['E2 Bouncer', '.e2-bouncer__form']])
    await expect(page.locator('.e2-bouncer__room-list a', { hasText: 'Political Asylum' })).toBeVisible(wait)
    await page.locator('.e2-bouncer__select').selectOption('Political Asylum')
  })

  test('an admin opens the staff ones', async ({ page }) => {
    await loginAsE2EAdmin(page)
    await opens(page, [
      ['feed EDB', 'text=/Your current borged count: -?\\d/'],
      ['super mailbox', 'text=You can see messages for'],
      ['Websterbless', '.websterbless__table'],
      ['Recalculate XP', 'text=Admin: Look up another user'],
    ])
  })
})
