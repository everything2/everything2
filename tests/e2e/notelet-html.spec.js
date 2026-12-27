const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A notelet shows bold text, links and separate lines, in the nodelet and in the editor's preview.
 *
 * User: a throwaway e2e_tmp_* member (tools/e2e-member.pl, pw "blah") with the Notelet nodelet on,
 * removed after. Desktop only: phones have no notelet. Watch: `./tools/e2e-demo.sh notelet-html`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const NOTELET = 1290534

test('a notelet shows simple HTML, links and lines', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const name = `e2e_tmp_nhtml${Date.now() % 1e5}`
  const member = await demo.actor(browser, name)
  const { page } = member

  const reads = async (place) => {
    await expect(place).toBeVisible({ timeout: 10000 })
    await expect(place.locator('b')).toHaveText('To write')
    await expect(place.getByRole('link', { name: 'tea', exact: true })).toHaveAttribute('href', '/title/tea')
    await expect(place).not.toContainText('<')
    expect((await place.innerText()).trim().split(/\n+/)).toEqual(['To write', 'more about tea', 'a daylog'])
    await demo.show(place)
  }

  await demo.scenario('notelet-html', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a new member', { result: () => 'done' })
    await loginAs(page, name, 'blah')
    const saved = await page.request.post('/api/nodelets', { data: { nodelet_ids: [NOTELET] } })
    expect((await saved.json()).success, 'the Notelet nodelet is on').toBeTruthy()

    await page.goto('/title/Notelet+Editor')
    await demo.step(page, 'writes a notelet with bold text and a link')
    const box = page.locator('textarea[name="notelet_source"]')
    await expect(box).toBeVisible({ timeout: 10000 })
    await box.fill('<b>To write</b>\nmore about [tea]\na daylog')
    await demo.click(page.getByRole('button', { name: 'Submit', exact: true }))
    await expect(page.getByText('Notelet saved successfully!')).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'the preview shows them')
    await reads(page.locator('.notelet-editor__preview-box'))

    await demo.step(page, 'and so does the notelet, on another page')
    await page.goto('/title/tea')
    await reads(page.locator('.notelet__content'))
  }, {
    cleanup: () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the member',
      { result: (o) => o.trim().replace(/\n/g, ', ') })
  })
})
