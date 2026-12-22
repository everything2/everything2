const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * A registry's creator edits its title and introduction from the registry's own page.
 *
 * The creator makes a registry, clicks Edit, and saves a new title and introduction: the page and
 * its heading change at once and are still there after a reload. An unrecorded second member sees
 * the new introduction and no Edit button.
 *
 * Users: a throwaway e2e_tmp_* member at level 8 (the level that can make registries), removed
 * with the registry afterwards; normaluser14, who only looks.
 * Watch: `./tools/e2e-demo.sh registry-edit` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test("a registry's creator edits its title and introduction", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const creator = await demo.actor(browser, 'the creator', '#38495e')
  const { page } = creator
  const n = Date.now() % 1e6
  const name = `e2e_tmp_reg${n}`
  const visitorCtx = await browser.newContext()
  const visitor = await visitorCtx.newPage()

  const cleanup = async () => {
    await visitorCtx.close()
    await demo.shell(creator, `${MEMBER_TOOL} remove ${name}`, 'removes the test member and their registry', { result: (o) => o.trim() })
  }

  await demo.scenario('registry-edit', [creator], async () => {
    await demo.shell(creator, `${MEMBER_TOOL} create ${name} --level 8`, 'makes a level 8 member', { result: () => name })
    await loginAs(page, name, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    await demo.step(page, 'makes a registry')
    const made = await (await page.request.post('/api/create_a_registry/create', {
      data: { title: `Favourite teas ${n}`, description: 'What do you drnik?', input_style: 'text' } })).json()
    expect(made.node_id, `the registry is made (${JSON.stringify(made)})`).toBeTruthy()
    await page.goto(`/node/${made.node_id}`)
    await expect(page.locator('.registry__description')).toHaveText('What do you drnik?', { timeout: 10000 })
    await demo.show(page.locator('.registry__description'))

    await demo.step(page, 'clicks Edit and corrects it')
    await demo.click(page.locator('.registry__author-section').getByRole('button', { name: 'Edit' }))
    await page.getByLabel('Title:').fill(`Favorite teas ${n}`)
    await page.getByLabel('Introduction:').fill('What do you drink? Name the <b>one</b> you reach for first.')
    await demo.show(page.locator('.registry__details-form'))
    await demo.click(page.getByRole('button', { name: 'Save' }))
    const intro = page.locator('.registry__description')
    await expect(intro, 'the new introduction shows').toHaveText('What do you drink? Name the one you reach for first.', { timeout: 10000 })
    await expect(page.locator('h1').first(), 'and the page heading').toContainText(`Favorite teas ${n}`)
    await demo.show(intro)

    await demo.step(page, 'reloads the page')
    await page.reload()
    await expect(intro).toHaveText('What do you drink? Name the one you reach for first.', { timeout: 10000 })
    const title = page.getByText(`Favorite teas ${n}`, { exact: true })
    await expect(title, 'the title shows once, as the heading').toHaveCount(1)
    await demo.show(title)

    await loginAs(visitor, 'normaluser14', 'blah')
    await visitor.goto(`/node/${made.node_id}`)
    await expect(visitor.locator('.registry__description')).toContainText('What do you drink?', { timeout: 10000 })
    await expect(visitor.locator('.registry__author-section').getByRole('button', { name: 'Edit' })).toHaveCount(0)
    await demo.note(creator, 'another member opens the registry', 'They see the new introduction, and have no Edit button.')
  }, { cleanup })
})
