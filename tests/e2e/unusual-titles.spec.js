const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Links whose title, type or author needs care in an address lead where they say: a backslash, a
 * percent code, an accent stored as an entity, and a link that names a usergroup.
 *
 * Makes three topics and a draft, and deletes them. Watch: `./tools/e2e-demo.sh unusual-titles`.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

test('links with unusual titles lead to their pages', async ({ browser }) => {
  const stamp = Date.now()
  const topics = [
    { stored: `c:\\windows ${stamp}`, link: `c:\\windows ${stamp}` },
    { stored: `100%25 wool ${stamp}`, link: `100%25 wool ${stamp}` },
    { stored: `M&uuml;ller ${stamp}`, link: `Müller ${stamp}` }
  ]
  const writer = await demo.actor(browser, 'root (a writer)', '#38495e')
  const { page } = writer
  const made = []
  const post = async (path, data) => (await page.request.post(path, { data })).json()

  await demo.scenario('unusual-titles', [writer], async () => {
    await loginAs(page, 'root', 'blah')
    await demo.note(writer, 'Setup', 'makes three topics with unusual titles, and a draft that links to them')
    for (const { stored } of topics) {
      const topic = await post('/api/node/create', { type: 'e2node', title: stored })
      expect(topic.success, `"${stored}" is made`).toBeTruthy()
      made.push(topic.node_id)
    }
    const links = [...topics.map(({ link }) => `[${link}]`), '[edev[usergroup]|the developers]']
    const { draft } = await post('/api/drafts', { title: `Links ${stamp}`, doctext: `<p>${links.join('</p><p>')}</p>` })
    made.push(draft.node_id)

    const opens = async (name, id) => {
      await page.goto(`/node/${draft.node_id}`)
      await demo.step(page, `follows the link "${name}"`)
      await demo.click(page.locator('a.e2-link', { hasText: name }))
      await expect.poll(() => page.evaluate(() => window.e2?.node_id), { timeout: 10000 }).toBe(id)
      const heading = page.locator('h1').first()
      await expect(heading).toBeVisible()
      await demo.show(heading)
    }
    for (const [i, { link }] of topics.entries()) await opens(link, made[i])

    await page.goto(`/node/${draft.node_id}`)
    await demo.step(page, 'follows the link to a usergroup, "the developers"')
    await demo.click(page.locator('a.e2-link', { hasText: 'the developers' }))
    await expect(page.locator('h1').first()).toContainText('edev', { timeout: 10000 })
    await demo.show(page.locator('h1').first())
  }, {
    cleanup: async () => {
      for (const id of made) await page.request.post(`/api/nodes/${id}/action/delete`, { data: {} })
    }
  })
})
