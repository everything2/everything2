const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAsE2EAdmin } = require('./fixtures/auth')

/**
 * The lines on draft and collaboration pages, measured.
 *
 *   - A draft has buttons above and below the line under its title: both rows keep 8px off it,
 *     with the same gap between buttons, and the page doesn't scroll sideways (#4975).
 *   - A collaboration has no second line between its edit/delete links and its content, on its
 *     own page or its edit page (#4974).
 *   - Other pages' title line is where it was.
 *
 * User: e2e_admin. The draft and the collaboration are made for the run and deleted afterwards.
 * Watch: `./tools/e2e-demo.sh page-line-spacing` (E2E_DEMO_DEVICE=mobile too).
 */
test('drafts keep their buttons off the title line, collaborations have only that line', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'e2e_admin', '#38495e')
  const { page } = admin
  const n = Date.now() % 1e6
  let draftId, collabId

  const cleanup = async () => {
    if (draftId) await page.request.delete(`/api/drafts/${draftId}`).catch(() => {})
    if (collabId) await page.request.post(`/api/collaborations/${collabId}/action/delete`).catch(() => {})
  }
  const sideways = () => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)

  await demo.scenario('page-line-spacing', [admin], async () => {
    await loginAsE2EAdmin(page)
    draftId = (await (await page.request.post('/api/drafts',
      { data: { title: `Spacing draft ${n}`, doctext: '<p>A few words.</p>' } })).json()).draft.node_id
    collabId = (await (await page.request.post('/api/node/create',
      { data: { type: 'collaboration', title: `Spacing outline ${n}` } })).json()).node_id
    expect(collabId, 'the collaboration is made').toBeTruthy()

    await demo.step(page, 'opens a draft: the buttons sit clear of the line, above and below')
    await page.goto(`/node/${draftId}`)
    const toolbar = page.locator('.draft-page__toolbar')
    await expect(toolbar).toBeVisible({ timeout: 10000 })
    await expect(page.locator('.page-actions .e2-action-chip').last()).toBeVisible({ timeout: 10000 })
    const draft = await page.evaluate(() => {
      const rects = (selector) => [...document.querySelectorAll(selector)].map((el) => el.getBoundingClientRect())
      const row = document.querySelector('.page-header__title-row')
      const line = row.getBoundingClientRect().bottom - parseFloat(getComputedStyle(row).borderBottomWidth)
      const above = rects('.page-actions .e2-action-chip')
      const below = rects('.draft-page__toolbar .e2-action-chip')
      const gap = (r) => Math.round(r[1].left - r[0].right)
      return {
        above: Math.round(line - Math.max(...above.map((r) => r.bottom))),
        below: Math.round(Math.min(...below.map((r) => r.top)) - row.getBoundingClientRect().bottom),
        gaps: [gap(above), gap(below)],
      }
    })
    expect(draft.above, 'room above the line').toBeGreaterThanOrEqual(8)
    expect(draft.below, 'room below the line').toBeGreaterThanOrEqual(8)
    expect(draft.gaps, 'the same gap between buttons in both rows').toEqual([8, 8])
    expect(await sideways(), 'nothing pushes the page wider').toBeLessThanOrEqual(0)
    await demo.show(page.locator('#pageheader'))
    await demo.show(toolbar)

    const lineUnder = (selector) => page.locator(selector).evaluate((el) => {
      const s = getComputedStyle(el)
      return [s.borderBottomWidth, s.paddingBottom, s.marginBottom]
    })
    await demo.step(page, 'opens a collaboration: no line under edit and delete')
    await page.goto(`/node/${collabId}`)
    const header = page.locator('.collab__header')
    await expect(header.locator('.collab__edit-link')).toBeVisible({ timeout: 10000 })
    expect(await lineUnder('.collab__header')).toEqual(['0px', '0px', '16px'])
    await demo.show(header)

    await demo.step(page, 'and none on its edit page')
    await page.goto(`/node/${collabId}?displaytype=useredit`)
    const editHeader = page.locator('.collab-edit__header')
    await expect(editHeader).toBeVisible({ timeout: 10000 })
    expect(await lineUnder('.collab-edit__header')).toEqual(['0px', '0px', '16px'])
    await demo.show(editHeader)

    // Other pages' line hasn't moved
    expect(await lineUnder('.page-header__title-row')).toEqual(['2px', '2px', '2px'])
  }, { cleanup })
})
