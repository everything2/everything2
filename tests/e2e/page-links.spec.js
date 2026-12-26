const { test, expect } = require('@playwright/test')
const { loginAs, loginAsRoot, loginAsE2EEditor } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * More pages opened by a link that says what to show: the link works, what's on the page leads on
 * to the next one, and Back returns.
 *
 * Users: normaluser13, e2e_editor and root, who only look. Nothing is changed.
 * Watch: `./tools/e2e-demo.sh page-links` (E2E_DEMO_DEVICE=mobile too).
 */
test.describe('links that say what a page shows', () => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const wait = { timeout: 15000 }

  test('a visitor browses the Log Archive by month', async ({ page }) => {
    const showing = async (month, year) => {
      await expect(page.locator('.log-archive__select').first()).toHaveValue(String(month), wait)
      await expect(page.locator('.log-archive__select').last()).toHaveValue(String(year))
    }
    await page.goto('/title/Log%20Archive?m=1&y=2003')
    await showing(1, 2003)
    await page.locator('.log-archive__nav-links a').first().click()
    await expect(page).toHaveURL(/m=12&y=2002/)
    await showing(12, 2002)
    await page.goBack()
    await showing(1, 2003)
    await page.locator('.log-archive__nav-links a').last().click()
    await showing(2, 2003)

    await page.locator('.log-archive__select').first().selectOption('7')
    await page.getByRole('button', { name: 'Get Logs' }).click()
    await expect(page).toHaveURL(/m=7&y=2003/)
    await showing(7, 2003)
  })

  test('a visitor with an emailed link that has run out gets a way to a new one', async ({ page }) => {
    await page.goto('/title/Confirm%20Password?user=root&action=reset&expiry=1000000000&token=x')
    await expect(page.locator('.confirm-password a[href^="/node/"]').first()).toBeVisible(wait)
    await expect(page.locator('.confirm-password input[type="password"]')).toHaveCount(0)
  })

  test('a member sorts and filters The Catwalk', async ({ browser }) => {
    const member = await demo.actor(browser, 'normaluser13 (a member)', '#38495e')
    const { page } = member
    const titles = () => page.locator('.catwalk__table tbody tr td:first-child').allTextContents()

    await demo.scenario('page-links-catwalk', [member], async () => {
      await loginAs(page, 'normaluser13', 'blah')

      await demo.step(page, 'follows a link to every style, last title first')
      await page.goto('/title/The%20Catwalk?ListNodesOfType_Sort=nameD')
      await expect(page.locator('.catwalk__select')).toHaveValue('nameD', wait)
      const all = await titles()
      expect(all.length).toBeGreaterThan(1)
      await demo.show(page.locator('.catwalk__table tbody tr').first())

      await demo.step(page, 'asks for one author\'s only')
      const author = await page.locator('.catwalk__table tbody tr td:nth-child(2) a').first().textContent()
      await page.locator('.catwalk__input').fill(author)
      await demo.click(page.getByRole('button', { name: 'Fetch!' }))
      await expect(page).toHaveURL(/filter_user=/)
      await expect(page.locator('.catwalk__filter-desc')).toContainText(`Created by ${author}`, wait)
      await expect(page.locator('.catwalk__select')).toHaveValue('nameD')
      const authors = await page.locator('.catwalk__table tbody tr td:nth-child(2)').allTextContents()
      expect([...new Set(authors)]).toEqual([author])
      await demo.show(page.locator('.catwalk__filter-desc'))

      await demo.step(page, 'goes back: every style again')
      await page.goBack()
      await expect(page.locator('.catwalk__filter-desc')).toContainText(/ of \d+/, wait)
      expect(await titles()).toEqual(all)
    })
  })

  test('staff open the pages that name someone', async ({ browser }) => {
    const admin = await demo.actor(browser, 'root (admin)', '#38495e')
    const editor = await demo.actor(browser, 'e2e_editor (editor)', '#2f6f8f')

    await demo.scenario('page-links-staff', [admin, editor], async () => {
      await Promise.all([loginAsRoot(admin.page), loginAsE2EEditor(editor.page)])

      await demo.step(admin.page, 'looks up another member\'s Golden Trinkets')
      await admin.page.goto('/title/Golden%20Trinkets')
      await expect(admin.page.getByText('No other given')).toBeVisible(wait)
      await admin.page.locator('.golden-trinkets__input').fill('normaluser1')
      await demo.click(admin.page.getByRole('button', { name: 'Lookup' }))
      await expect(admin.page).toHaveURL(/username=normaluser1/)
      const result = admin.page.locator('.golden-trinkets__result-box')
      await expect(result).toContainText(/normaluser1's karma: -?\d+/, wait)
      await demo.show(result)
      await admin.page.goBack()
      await expect(admin.page.getByText('No other given')).toBeVisible(wait)

      await demo.step(editor.page, 'the same link shows an editor only their own')
      await editor.page.goto('/title/Golden%20Trinkets?username=normaluser1')
      await expect(editor.page.locator('.golden-trinkets__message')).toBeVisible(wait)
      await expect(editor.page.locator('.golden-trinkets__admin-box')).toHaveCount(0)

      await demo.step(editor.page, 'opens the Altar for a member, without removing anything')
      await editor.page.goto('/title/Altar%20of%20Sacrifice?author=normaluser1')
      await expect(editor.page.locator('.altar__form, .altar__fieldset').first()).toContainText('normaluser1', wait)
      await editor.page.goto('/title/Altar%20of%20Sacrifice?author=nobody%20by%20this%20name')
      await expect(editor.page.locator('.altar__error')).toHaveText('nobody by this name is not a user.', wait)

      await demo.step(editor.page, 'and counts a week of writing in Manna from Heaven')
      await editor.page.goto('/title/Manna%20from%20heaven?days=7')
      await expect(editor.page.getByText('over the last 7 days')).toBeVisible(wait)
      await demo.show(editor.page.getByText('over the last 7 days'))
    })
  })
})
