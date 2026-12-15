const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * The front pages use their width, and long titles stay inside their cards (#4891).
 *
 * A guest opens the front page: New Writeups runs across the page in columns. Then a member
 * signs in: New Writeups spans the content area, and the link cards (Logs, Cool User Picks!,
 * Staff Picks) sit beside Cream of the Cool, or side by side when there is none (the dev
 * default), each only as tall as its own list. On a phone (E2E_DEMO_DEVICE=mobile) everything
 * stacks in one column.
 *
 * On each page the harness gives a title a 70-character word with no spaces (a URL or a long
 * coined word looks like this) and checks nothing runs past its box. Read-only: normaluser10
 * (pw "blah") only views pages, so it can run beside any other spec.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER = 'normaluser10'
const LONG = 'Supercalifragilisticexpialidocious_antidisestablishmentarianism_title'
const ITEMS = '.new-writeups-card-body .contentinfo, .welcome-link-item'

/** Give the first title matching each selector a long unbroken word (in the page only). */
async function lengthenTitles(actor, selectors) {
  await demo.note(actor, 'Long title', `gives a title a ${LONG.length}-character word with no spaces (in this page only)`)
  await actor.page.evaluate(([sels, long]) => {
    for (const sel of sels) {
      const el = document.querySelector(sel)
      if (el) el.textContent = long
    }
  }, [selectors, LONG])
}

/** Entries whose content is wider than their box. */
const overflowing = (page) => page.evaluate((sel) =>
  [...document.querySelectorAll(sel)]
    .filter((e) => e.scrollWidth > e.clientWidth + 1)
    .map((e) => e.textContent.trim().slice(0, 50)), ITEMS)

const columnCount = (page) => page.locator('.new-writeups-list').evaluate((el) => {
  const cols = getComputedStyle(el).gridTemplateColumns
  return cols === 'none' ? 1 : cols.split(' ').length
})

const box = async (locator) => locator.boundingBox()

test('the front pages use their width and keep long titles inside the cards', async ({ browser }) => {
  const visitor = await demo.actor(browser, `guest, then ${MEMBER}`, '#38495e')
  const { page } = visitor
  const mobile = visitor.device === 'mobile'

  await demo.scenario('front-page-layout', [visitor], async () => {
    // ---- Guest front page ----
    await demo.step(page, 'opens the front page as a guest')
    await page.goto('/')
    const guestCard = page.locator('.guest-new-writeups-section .new-writeups-card')
    await expect(guestCard).toBeVisible({ timeout: 10000 })

    const guestCols = await columnCount(page)
    if (mobile) expect(guestCols).toBe(1)
    else expect(guestCols).toBeGreaterThanOrEqual(2)
    await demo.show(guestCard)

    await lengthenTitles(visitor, ['.new-writeups-card-body .contentinfo a.title'])
    expect(await overflowing(page)).toEqual([])
    await demo.show(page.locator('.new-writeups-card-body .contentinfo', { hasText: LONG }))

    // ---- Member front page ----
    await demo.step(page, `signs in as ${MEMBER}`)
    await loginAs(page, MEMBER, 'blah')
    await page.goto('/')
    const container = page.locator('#welcomecontent')
    const card = container.locator('.new-writeups-card')
    await expect(card).toBeVisible({ timeout: 10000 })

    // New Writeups spans the content area, in columns on a desktop.
    const [cBox, nwBox] = [await box(container), await box(card)]
    expect(nwBox.width).toBeGreaterThan(cBox.width * 0.9)
    const memberCols = await columnCount(page)
    if (mobile) expect(memberCols).toBe(1)
    else expect(memberCols).toBeGreaterThanOrEqual(2)
    await demo.show(card)

    // The link cards: beside Cream of the Cool, side by side, or (phone) stacked.
    const cards = container.locator('.welcome-rail .welcome-card')
    expect(await cards.count()).toBeGreaterThanOrEqual(2)
    const boxes = []
    for (let i = 0; i < await cards.count(); i++) boxes.push(await box(cards.nth(i)))
    const feature = container.locator('.welcome-feature')
    const hasFeature = (await feature.count()) > 0

    if (mobile) {
      await demo.step(page, 'scrolls down: the cards stack in one column')
      for (let i = 1; i < boxes.length; i++) expect(boxes[i].y).toBeGreaterThanOrEqual(boxes[i - 1].y + boxes[i - 1].height)
    } else if (hasFeature) {
      await demo.step(page, 'Cream of the Cool in the wide column, the link cards beside it')
      const fBox = await box(feature)
      for (const b of boxes) expect(b.x).toBeGreaterThan(fBox.x + fBox.width)
      expect(fBox.width).toBeGreaterThan(boxes[0].width)
      await demo.show(feature)
    } else {
      await demo.step(page, 'no Cream of the Cool today: the link cards sit side by side')
      // Logs and Cool User Picks! share a row (Staff Picks joins them when there's room)...
      expect(Math.abs(boxes[1].y - boxes[0].y)).toBeLessThan(2)
      expect(boxes[1].x).toBeGreaterThan(boxes[0].x + boxes[0].width)
      // ...and each is only as tall as its own list: Logs (3 links) is shorter.
      expect(boxes[0].height).toBeLessThan(boxes[1].height - 20)
    }
    await demo.show(container.locator('.welcome-rail'))

    await lengthenTitles(visitor, [
      '#welcomecontent .new-writeups-card-body .contentinfo a.title',
      '#welcomecontent .welcome-rail .welcome-card:nth-child(2) .welcome-link',
    ])
    expect(await overflowing(page)).toEqual([])
    await demo.show(container.locator('.new-writeups-card-body .contentinfo', { hasText: LONG }))
    await demo.show(container.locator('.welcome-link-item', { hasText: LONG }))
  })
})
