const { test, expect } = require('@playwright/test')
const { loginAsGenericDev } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A nodetype page lists who its permissions name (#4762).
 *
 * Each of Authorized Readers / Creators / Deleters shows the usergroup it names, with the
 * group's members, and says when the value is inherited from the parent type. An empty readers or
 * creators field allows anyone, which the page says. (They all used to read "none".)
 *
 * User: genericdev (pw "blah"), a developer: nodetype pages are readable by edev. Read-only, so
 * it shares the user safely with other specs. No setup.
 * Watch: `./tools/e2e-demo.sh nodetype-permissions`.
 */
test('a developer sees who each nodetype permission names', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const dev = await demo.actor(browser, 'genericdev (a developer)', '#38495e')
  const { page } = dev

  const permission = (heading) =>
    page.locator('.nodetype__header', { hasText: heading }).locator('xpath=following-sibling::div[1]')

  await demo.scenario('nodetype-permissions', [dev], async () => {
    await loginAsGenericDev(page)

    await demo.step(page, 'opens the oppressor_superdoc nodetype')
    await page.goto('/node/nodetype/oppressor_superdoc')
    const readers = permission('Authorized Readers')
    await expect(readers, 'readers name the group').toContainText('Content Editors (usergroup)', { timeout: 15000 })
    await expect(readers.locator('.nodetype__members li'), 'with its members listed').not.toHaveCount(0)
    await demo.show(readers)
    const deleters = permission('Authorized Deleters')
    await expect(deleters).toContainText('e2gods (usergroup)')
    await demo.show(deleters)

    await demo.step(page, 'opens the schema nodetype, whose readers come from its parent type')
    await page.goto('/node/nodetype/schema')
    const inherited = permission('Authorized Readers')
    await expect(inherited, 'an inherited permission says so, and an empty one allows anyone')
      .toHaveText('anyone (inherited from parent)', { timeout: 15000 })
    await demo.show(inherited)
    await expect(permission('Authorized Creators')).toContainText('gods (usergroup)')
    await demo.show(permission('Authorized Creators'))

    // The first view caches the derived type on that worker; the label used to vanish on
    // every view after that (#4874). Reload enough times to land on each warm worker again.
    await demo.step(page, 'reloads the schema nodetype a few times')
    for (let i = 0; i < 8; i++) {
      await page.reload()
      await expect(inherited, `still inherited on view ${i + 2}`)
        .toHaveText('anyone (inherited from parent)', { timeout: 15000 })
    }
    await demo.show(inherited)
  })
})
