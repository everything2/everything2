const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member's registry entry shows, links and formatting intact, on the registry and on Recent
 * Registry Entries.
 *
 * The member fills in "Favorite Programming Language" with a [link] in the data and an <abbr> in
 * the comments. Both the registry's own table and Recent Registry Entries render the entry: the
 * link goes to its node, and the abbreviation keeps its hover title.
 *
 * User: normaluser13 (pw "blah"); no other spec uses them. Their entry is deleted afterwards.
 * Watch: `./tools/e2e-demo.sh registry-entries`.
 */
const REGISTRY = 'Favorite Programming Language'

test("a member's registry entry shows with its links and formatting", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'normaluser13 (a member)', '#38495e')
  const { page } = member
  const word = `re${Date.now().toString(36)}`
  let registryId

  const cleanup = async () => {
    if (registryId) await page.request.post(`/api/registrations/${registryId}/action/delete`, { data: {} }).catch(() => {})
  }

  await demo.scenario('registry-entries', [member], async () => {
    await loginAs(page, 'normaluser13', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, `opens the "${REGISTRY}" registry and fills in an entry`)
    await page.goto(`/title/${encodeURIComponent(REGISTRY)}`)
    const form = page.locator('form', { has: page.locator('.registry__submit-button') })
    await form.getByPlaceholder('Enter your data...').fill(`Perl, mostly for [tomato] scripts ${word}`)
    await form.getByPlaceholder('Add any comments...')
      .fill('<abbr title="Practical Extraction and Report Language">PERL</abbr> since 1999')
    registryId = await page.evaluate(() => window.e2 && window.e2.node_id)

    await demo.step(page, 'clicks Submit')
    await demo.click(form.locator('.registry__submit-button'))
    const row = page.locator('.registry__tr', { hasText: word })
    await expect(row, 'their entry is in the registry').toBeVisible({ timeout: 10000 })
    await expect(row.locator('a', { hasText: 'tomato' }), 'its [link] goes to the node').toHaveAttribute('href', '/title/tomato')
    await expect(row.locator('abbr'), 'and the abbreviation keeps its title')
      .toHaveAttribute('title', 'Practical Extraction and Report Language')
    await demo.show(row)

    await demo.step(page, 'opens Recent Registry Entries')
    await page.goto('/title/Recent%20Registry%20Entries')
    const recent = page.locator('.recent-registry-entries__table tr', { hasText: word })
    await expect(recent, 'their entry is listed').toContainText('normaluser13', { timeout: 15000 })
    await expect(recent).toContainText(REGISTRY)
    await expect(recent.locator('a', { hasText: 'tomato' }), 'with its link').toHaveAttribute('href', '/title/tomato')
    const abbr = recent.locator('abbr')
    await expect(abbr, 'and its abbreviation').toHaveText('PERL')
    await expect(abbr).toHaveAttribute('title', 'Practical Extraction and Report Language')
    await abbr.hover()
    await demo.show(recent)
  }, { cleanup })
})
