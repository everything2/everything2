const { test, expect } = require('@playwright/test')
const { loginAsGenericDev } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A maintenance node's page names the nodetype it maintains (#4763).
 *
 * "writeup maintenance create" maintains the writeup nodetype, so its Maintains Nodetype field
 * links "writeup" (it used to say "Nodetype 117").
 *
 * User: genericdev (pw "blah"), a developer: maintenance nodes are readable by edev. Read-only, so
 * it shares the user safely with other specs. No setup.
 * Watch: `./tools/e2e-demo.sh maintenance-nodetype`.
 */
test('a developer sees which nodetype a maintenance node maintains', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 120000 : 60000)
  const dev = await demo.actor(browser, 'genericdev (a developer)', '#38495e')
  const { page } = dev

  await demo.scenario('maintenance-nodetype', [dev], async () => {
    await loginAsGenericDev(page)

    await demo.step(page, 'opens the "writeup maintenance create" maintenance node')
    await page.goto('/node/maintenance/writeup%20maintenance%20create')
    const field = page.locator('.dev-display__header', { hasText: 'Maintains Nodetype' })
      .locator('xpath=following-sibling::div[1]')
    await expect(field, 'it names the writeup nodetype').toHaveText('writeup', { timeout: 15000 })
    await expect(field.locator('a'), 'as a link').toHaveCount(1)
    await demo.show(field)
  })
})
