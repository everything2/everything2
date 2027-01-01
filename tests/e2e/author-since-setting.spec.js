const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * "Show how long ago the author was here": a member turns it off in Settings > Advanced, and
 * writeups leave it out both on the e2node's page and on their own (#5218).
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah").
 * Watch: `./tools/e2e-demo.sh author-since-setting`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const LABEL = 'Show how long ago the author was here'

test('a member turns off how long ago authors were here', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const reader = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = reader
  const n = Date.now() % 1e5
  const [author, viewer] = [`e2e_tmp_asa${n}`, `e2e_tmp_asv${n}`]
  let made

  const cleanup = () => demo.shell(reader, `${MEMBER_TOOL} remove ${viewer} ${author}`,
    'removes the test members and what they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })

  const byline = page.locator('.wu_author')
  const since = page.locator('.wu_author_lastseen')
  const open = async (id) => {
    await page.goto(`/node/${id}`)
    await expect(byline).toContainText(author, { timeout: 10000 })
  }

  await demo.scenario('author-since-setting', [reader], async () => {
    const out = await demo.shell(reader,
      `${MEMBER_TOOL} create ${author} --writeup && ${MEMBER_TOOL} create ${viewer}`,
      'makes an author with a writeup, and our member', { result: () => '2 members' })
    made = JSON.parse(out.trim().split('\n')[0])
    await demo.step(page, 'the author signs in, and so was here just now')
    await loginAs(page, author, 'blah')
    await page.goto('/')
    await page.context().clearCookies()
    await page.goto('/')
    await demo.step(page, 'our member signs in')
    await loginAs(page, viewer, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    await demo.step(page, 'opens an e2node: the writeup says how long ago its author was here')
    await open(made.e2node)
    await expect(since).toBeVisible()
    await demo.show(since)

    await demo.step(page, `in Settings > Advanced, unticks "${LABEL}" and saves`)
    await page.goto('/title/Settings#advanced')
    const label = page.locator(`label:has(strong:text("${LABEL}"))`)
    await demo.click(label)
    await expect(label.locator('input[type="checkbox"]')).not.toBeChecked()
    await demo.click(page.locator('button:has-text("Save Changes"):not([disabled])'))
    await expect(page.locator('button:has-text("Save Changes")[disabled]')).toBeVisible({ timeout: 10000 })

    await demo.step(page, "opens the writeup's own page: it's left out")
    await open(made.writeup)
    await expect(since).toHaveCount(0)
    await demo.show(byline)

    await demo.step(page, "opens the e2node again: it's left out there too")
    await open(made.e2node)
    await expect(since).toHaveCount(0)
    await demo.show(byline)
  }, { cleanup })
})
