const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Writeup pages leave out what a member asked not to see, and say how many below the list.
 *
 * Three members write on one e2node: one ordinary writeup, one sunk to reputation -12, and one by
 * someone our member is about to abominate. Our member opens the page: the low-reputation writeup
 * is left out (the site default hides -8 and below), "1 writeup hidden" sits below the list, and
 * "show" brings it back. They abominate an author in the Pit of Abomination: now "2 writeups hidden",
 * without saying who or why. In Settings they choose "Never hide" for low reputation: the sunk
 * writeup is back, and the abomination still holds.
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah").
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('writeup pages leave out abominated authors and low reputation, counted below the list', async ({ browser }) => {
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = member
  const n = Date.now() % 1e5
  const names = { viewer: `e2e_tmp_hwv${n}`, fine: `e2e_tmp_hwf${n}`, sunk: `e2e_tmp_hwl${n}`, abom: `e2e_tmp_hwa${n}` }
  const wu = {}
  let e2node

  const cleanup = () => demo.shell(member,
    `${MEMBER_TOOL} remove ${names.viewer} ${names.abom} ${names.sunk} ${names.fine}`,
    'removes the test members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })

  const writeup = (key) => page.locator(`article#writeup_${wu[key]}`)
  // the line must be the last thing in the writeup list, never between writeups
  const note = page.locator('main.e2node-writeups > .hidden-writeups-note:last-child')
  const openE2node = async () => {
    await page.goto(`/node/${e2node}`)
    await expect(writeup('fine')).toBeVisible({ timeout: 10000 })
  }

  await demo.scenario('hidden-writeups', [member], async () => {
    const first = await demo.shell(member, `${MEMBER_TOOL} create ${names.fine} --writeup`,
      'makes a member with an ordinary writeup', { result: () => 'reputation 0' })
    const made = JSON.parse(first.trim())
    e2node = made.e2node
    wu.fine = made.writeup

    const rest = await demo.shell(member,
      `${MEMBER_TOOL} create ${names.sunk} --writeup --on-e2node ${e2node} --reputation -12 && ` +
      `${MEMBER_TOOL} create ${names.abom} --writeup --on-e2node ${e2node} && ` +
      `${MEMBER_TOOL} create ${names.viewer}`,
      'adds a writeup at reputation -12, one by a soon-to-be-abominated author, and our member',
      { result: (o) => o.trim().split('\n').length + ' members' })
    const [sunk, abom] = rest.trim().split('\n').map((l) => JSON.parse(l))
    wu.sunk = sunk.writeup
    wu.abom = abom.writeup

    await loginAs(page, names.viewer, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    // 1. Low reputation is left out by the site default, counted below, and "show" brings it back.
    await demo.step(page, 'opens the e2node')
    await openE2node()
    await expect(writeup('abom'), 'the not-yet-abominated author is shown').toBeVisible()
    await expect(writeup('sunk'), 'the writeup at -12 is left out').toHaveCount(0)
    await expect(note, 'one line below the list counts it').toHaveText('1 writeup hidden. show')
    await demo.show(note)

    await demo.step(page, 'clicks "show"')
    // The page never had the hidden writeup; "show" fetches it
    const fetched = page.waitForResponse((r) => r.url().includes(`/api/e2node/${e2node}/writeups`), { timeout: 10000 })
    await demo.click(note.getByRole('button', { name: 'show' }))
    expect((await (await fetched).json()).success, 'the writeups are fetched').toBeTruthy()
    await expect(writeup('sunk'), 'it is back').toBeVisible({ timeout: 10000 })
    await expect(note, 'and the line goes').toHaveCount(0)
    await demo.show(writeup('sunk'))

    // 2. Abominate an author in the Pit: their writeup is left out too.
    await demo.step(page, `abominates ${names.abom} in the Pit of Abomination`)
    await page.goto('/title/Pit%20of%20Abomination')
    const search = page.getByPlaceholder('Search for a user to block...')
    await expect(search).toBeVisible({ timeout: 10000 })
    await search.fill(names.abom)
    await demo.click(page.getByRole('button', { name: 'Block User' }))
    const list = page.locator('.user-manager__list')
    await expect(list, 'they are in the Pit').toContainText(names.abom, { timeout: 10000 })
    await demo.show(list)

    await demo.step(page, 'goes back to the e2node')
    await openE2node()
    await expect(writeup('abom'), "the abominated author's writeup is left out").toHaveCount(0)
    await expect(writeup('sunk'), 'low reputation is still left out').toHaveCount(0)
    await expect(note, "two hidden, without saying who or why").toHaveText('2 writeups hidden. show')
    await demo.show(note)

    // 3. "Never hide" for low reputation, in Settings.
    await demo.step(page, 'in Settings > Advanced, chooses "Never hide" for low-reputation writeups and saves')
    await page.goto('/title/Settings#advanced')
    const setting = page.getByLabel('Low-reputation writeups:')
    await expect(setting).toBeVisible({ timeout: 10000 })
    await setting.scrollIntoViewIfNeeded()
    await setting.selectOption('none')
    await demo.show(setting)
    await demo.click(page.locator('button:has-text("Save Changes"):not([disabled])'))
    await expect(page.locator('button:has-text("Save Changes")[disabled]')).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'goes back to the e2node')
    await openE2node()
    await expect(writeup('sunk'), 'the writeup at -12 is shown').toBeVisible()
    await expect(writeup('abom'), 'the abomination still holds').toHaveCount(0)
    await expect(note).toHaveText('1 writeup hidden. show')
    await demo.show(writeup('sunk'))
    await demo.show(note)
  }, { cleanup })
})
