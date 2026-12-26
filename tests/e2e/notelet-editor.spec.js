const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The Notelet Editor keeps everything a member writes. Their level limits how much of it the
 * notelet shows, not how much is saved.
 *
 * User: a throwaway e2e_tmp_* member (tools/e2e-member.pl, pw "blah"), removed after.
 * Watch: `./tools/e2e-demo.sh notelet-editor`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('a long notelet is saved whole', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const name = `e2e_tmp_notes${Date.now() % 1e5}`
  const member = await demo.actor(browser, name)
  const { page } = member
  const notes = [...Array(40).keys()].map((n) => `${n + 1}. Something to write about one day`).join('\n')

  await demo.scenario('notelet-editor', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a new member', { result: () => 'done' })
    await loginAs(page, name, 'blah')
    await page.goto('/title/Notelet+Editor')

    await demo.step(page, `writes ${notes.length} characters of notes, and saves`)
    const box = page.locator('textarea[name="notelet_source"]')
    await expect(box).toBeVisible({ timeout: 10000 })
    await expect(page.getByText(/your maximum displayed length is 500 characters/)).toBeVisible()
    await box.fill(notes)
    await demo.click(page.getByRole('button', { name: 'Submit', exact: true }))
    const saved = page.getByText('Notelet saved successfully!')
    await expect(saved).toBeVisible({ timeout: 10000 })
    await demo.show(saved)

    await demo.step(page, 'comes back later: every line is still there')
    await page.reload()
    await expect(box).toHaveValue(notes, { timeout: 10000 })
    await box.evaluate((el) => { el.scrollTop = el.scrollHeight })
    await demo.show(box)

    await demo.step(page, 'and the first 500 characters are what the notelet shows')
    const length = page.getByText('Your filtered length is currently 500 characters.')
    await expect(length).toBeVisible()
    await demo.show(length)
  }, {
    cleanup: () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the member',
      { result: (o) => o.trim().replace(/\n/g, ', ') })
  })
})
