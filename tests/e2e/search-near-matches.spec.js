const { test, expect } = require('@playwright/test')
const { loginAsE2EUser, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * "Near Matches" on the search page also lists titles with a word that sounds like the one that was searched for
 * (#5083). Without it a search only finds the word itself.
 *
 * Watch it: `./tools/e2e-demo.sh search-near-matches`
 */
const pick = (from) => from[Math.floor(Math.random() * from.length)]
// Made up, and only this run's: "kodulamaru" and "kodulamaruh" sound the same
const word = () => Array.from({ length: 5 }, () => pick('bdgklmrt') + pick('aou')).join('')

test('"Near Matches" finds a title that sounds like the search', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const heard = word()
  const title = `The history of ${heard}h`
  const member = await demo.actor(browser, 'e2e_user (searching)', '#38495e')
  const { page } = member
  const adminCtx = await browser.newContext()
  const admin = await adminCtx.newPage()
  let id

  const cleanup = async () => {
    if (id) await admin.request.post(`/api/nodes/${id}/action/delete`).catch(() => {})
    await adminCtx.close()
  }

  await demo.scenario('search-near-matches', [member], async () => {
    await Promise.all([loginAsE2EUser(page), loginAsE2EAdmin(admin)])
    const made = await (await admin.request.post('/api/node/create', { data: { type: 'e2node', title } })).json()
    id = made.node_id
    expect(id, 'the e2node is made').toBeTruthy()
    await demo.note(member, `There is an e2node called "${title}"`, 'made in a session that is not recorded')

    await demo.step(page, `searches for "${heard}", which is how it sounds`)
    await page.goto(`/?node=${heard}&match_all=1`)
    const header = page.locator('.findings-header')
    await expect(header).toContainText("couldn't find anything", { timeout: 15000 })
    await demo.show(header)

    await demo.step(page, 'ticks "Near Matches" and searches again')
    await demo.click(page.locator('.findings-form input[name="soundex"]'))
    await demo.click(page.locator('.findings-form button[name="searchy"]'))
    const found = page.locator('.findings-item a', { hasText: title })
    await expect(found).toBeVisible({ timeout: 15000 })
    await demo.show(found)
  }, { cleanup })
})
