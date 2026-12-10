const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Each thing members do that can earn an achievement awards it on the spot (#4866).
 *
 * One test per trigger: publishing a writeup, giving a C!, being superblessed, spinning the
 * Wheel of Surprise, buying at the Gift Shop, and being added to a usergroup. (Votes are in
 * achievements.spec.js.) Each member starts one short of an achievement. They open My Achievements
 * and it is still to reach. Then the action happens through the real page. They open My
 * Achievements again: it is earned, and the page's own check (it checks everything on opening)
 * found nothing new, so the action is what awarded it.
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah"), so no
 * other spec's users change. e2e_admin (pw "test123") superblesses and edits edev; neither changes
 * any of e2e_admin's own settings.
 * Watch: `./tools/e2e-demo.sh achievement-triggers` (one video per trigger).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const stamp = () => Date.now() % 1e5 // sign-in takes names up to 20 characters

// Makes a throwaway member, shown as a harness step
const makeMember = async (actors, name, options, purpose) => {
  const out = await demo.shell(actors, `${MEMBER_TOOL} create ${name} ${options}`, purpose,
    { result: (o) => o.trim() })
  return JSON.parse(out.trim().split('\n').pop())
}

const removeMembers = (actors, names) => demo.shell(actors, `${MEMBER_TOOL} remove ${names.join(' ')}`,
  'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

// Opens My Achievements and returns what the check it makes on opening found
const openMyAchievements = async (page) => {
  const checked = page.waitForResponse((r) => r.url().includes('/api/achievements/check'), { timeout: 10000 })
  await page.goto('/title/My%20Achievements')
  return (await checked).json()
}

// Before: the achievement is still to reach, and opening the page doesn't award it
const stillToReach = async (page, achievement) => {
  await demo.step(page, 'opens My Achievements')
  const check = await openMyAchievements(page)
  expect(check.awarded, 'one short, so the page awards nothing').toEqual([])
  const item = page.locator('.my-achievements__list--left li', { hasText: achievement })
  await expect(item, `"${achievement}" is still to reach`).toHaveCount(1)
  await demo.show(item)
}

// After: earned, and the page's own check found nothing new, so the action awarded it
const earnedByTheAction = async (page, achievements) => {
  await demo.step(page, 'opens My Achievements again')
  const check = await openMyAchievements(page)
  expect(check.awarded, 'already awarded, so the page finds nothing new').toEqual([])
  await expect(page.getByText(/You just earned/)).toHaveCount(0)
  for (const achievement of achievements) {
    const item = page.locator('.my-achievements__list--earned li', { hasText: achievement })
    await expect(item, `"${achievement}" is earned`).toHaveCount(1)
    await demo.show(item)
  }
}

test.describe('achievements are awarded when members', () => {
  test('publish a writeup: Printing Press (10 in a month)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_pub${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const { page } = member
    const title = `Tenth this month ${stamp()}`

    await demo.scenario('achievement-publish', [member], async () => {
      await makeMember(member, name, '--writeups-this-month 9',
        'makes a member who has published 9 writeups this month')
      await loginAs(page, name, 'blah')
      await page.goto('/') // warm worker, the way members arrive
      await stillToReach(page, 'Printing Press')

      await demo.step(page, `opens a new nodeshell "${title}" and writes their tenth writeup`)
      const shell = await (await page.request.post('/api/node/create', { data: { type: 'e2node', title } })).json()
      expect(shell.success, 'the nodeshell is made').toBeTruthy()
      await page.goto(`/node/${shell.node_id}`)
      const editor = page.locator('.inline-editor .ProseMirror')
      await editor.waitFor({ timeout: 15000 })
      await editor.click()
      await page.keyboard.type('The tenth writeup this month.')
      await page.locator('.inline-editor-publish-row select.inline-editor-select').first().selectOption({ label: 'thing' })

      await demo.step(page, 'clicks Publish')
      const published = page.waitForResponse((r) => /\/api\/drafts\/\d+\/publish/.test(r.url()), { timeout: 15000 })
      await demo.click(page.locator('.inline-editor-publish-row').getByRole('button', { name: 'Publish' }))
      expect((await published).status(), 'the writeup is published').toBe(200) // the page moves on, so its body is gone
      await expect(page.locator('.writeup', { hasText: 'The tenth writeup this month.' })).toBeVisible({ timeout: 15000 })

      await earnedByTheAction(page, ['Printing Press'])
    }, { cleanup: () => removeMembers(member, [name]) })
  })

  test('give a C!: Ice Bucket (50 C!s given)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_cooler${stamp()}`
    const author = `e2e_tmp_author${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const { page } = member

    await demo.scenario('achievement-cool', [member], async () => {
      await makeMember(member, name, '--cools-given 49 --var cools=1',
        'makes a member who has given 49 C!s, with one C! left today')
      const wrote = await makeMember(member, author, '--writeup', `makes ${author}, who has a writeup`)
      await loginAs(page, name, 'blah')
      await page.goto('/') // warm worker, the way members arrive
      await stillToReach(page, 'Ice Bucket')

      await demo.step(page, `opens ${author}'s writeup and C!s it`)
      await page.goto(`/node/${wrote.e2node}`)
      const cooled = page.waitForResponse((r) => r.url().includes(`/api/cool/writeup/${wrote.writeup}`), { timeout: 10000 })
      await demo.click(page.getByTitle(`C! ${author}'s writeup`))
      const confirm = page.getByRole('button', { name: 'C!', exact: true })
      if (await confirm.isVisible({ timeout: 1500 }).catch(() => false)) await demo.click(confirm)
      expect((await (await cooled).json()).success, 'the C! is saved').toBeTruthy()

      await earnedByTheAction(page, ['Ice Bucket'])
    }, { cleanup: () => removeMembers(member, [name, author]) })
  })

  test('are superblessed: Favored by the Gods (karma 20)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_bless${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const admin = await demo.actor(browser, 'e2e_admin (an admin)', '#2f6f8f')

    await demo.scenario('achievement-bless', [member, admin], async () => {
      await makeMember([member, admin], name, '--karma 19', 'makes a member with karma 19')
      await Promise.all([loginAs(member.page, name, 'blah'), loginAs(admin.page, 'e2e_admin', 'test123')])
      await Promise.all([member.page.goto('/'), admin.page.goto('/')]) // warm workers
      await stillToReach(member.page, 'Favored by the Gods')

      await demo.step(admin.page, `superblesses ${name} with 5 GP`)
      await admin.page.goto('/title/Superbless')
      await admin.page.locator('input[placeholder="Enter username"]').first().fill(name)
      await admin.page.locator('input[type="number"]').first().fill('5')
      await demo.click(admin.page.getByRole('button', { name: 'Superbless', exact: true }))
      const given = admin.page.getByText(`User ${name} was given 5 GP`)
      await expect(given, 'the superbless is saved').toBeVisible({ timeout: 10000 })
      await demo.show(given)

      await earnedByTheAction(member.page, ['Favored by the Gods'])
    }, { cleanup: () => removeMembers([member, admin], [name]) })
  })

  test('spin the Wheel of Surprise: Big Wheels Keep on Turning (1,000 spins)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_wheel${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const { page } = member

    await demo.scenario('achievement-wheel', [member], async () => {
      await makeMember(member, name, '--gp 50 --var spin_wheel=999',
        'makes a member who has spun the wheel 999 times, with 50 GP')
      await loginAs(page, name, 'blah')
      await page.goto('/') // warm worker, the way members arrive
      await stillToReach(page, 'Big Wheels Keep on Turning')

      await demo.step(page, 'spins the Wheel of Surprise')
      await page.goto('/title/Wheel+of+Surprise')
      await demo.click(page.getByRole('button', { name: /Spin/ }))
      const result = page.locator('.wheel-of-surprise__result')
      await expect(result, 'the wheel lands').toBeVisible({ timeout: 10000 })
      await demo.show(result)

      await earnedByTheAction(page, ['Big Wheels Keep on Turning'])
    }, { cleanup: () => removeMembers(member, [name]) })
  })

  test('buy at the Gift Shop: This is a Token Badge and Eggs-ellent Work (100 each)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_shop${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const { page } = member

    await demo.scenario('achievement-giftshop', [member], async () => {
      await makeMember(member, name, '--level 7 --gp 100 --var tokens_bought=99 --var easter_eggs_bought=99',
        'makes a level 7 member who has bought 99 tokens and 99 eggs, with 100 GP')
      await loginAs(page, name, 'blah')
      await page.goto('/') // warm worker, the way members arrive
      await stillToReach(page, 'This is a Token Badge')
      await demo.show(page.locator('.my-achievements__list--left li', { hasText: 'Eggs-ellent Work' }))

      await page.goto('/title/E2%20Gift%20Shop')
      const section = (heading) => page.locator('.giftshop-section', { has: page.getByRole('heading', { name: heading }) })

      await demo.step(page, 'buys a token')
      const token = page.waitForResponse((r) => r.url().includes('/api/giftshop/buytoken'), { timeout: 10000 })
      await demo.click(section('The Gift of Topic').getByRole('button', { name: 'Buy Token' }))
      expect((await (await token).json()).success, 'the token is bought').toBeTruthy()

      await demo.step(page, 'buys an easter egg')
      const egg = page.waitForResponse((r) => r.url().includes('/api/giftshop/buyeggs'), { timeout: 10000 })
      await demo.click(section('The Gift of Eggs').getByRole('button', { name: 'Buy Easter Egg', exact: true }))
      expect((await (await egg).json()).success, 'the egg is bought').toBeTruthy()

      await earnedByTheAction(page, ['This is a Token Badge', 'Eggs-ellent Work'])
    }, { cleanup: () => removeMembers(member, [name]) })
  })

  test('are added to a usergroup: Code Monkey (edev)', async ({ browser }) => {
    test.setTimeout(demo.DEMO ? 180000 : 60000)
    const name = `e2e_tmp_joiner${stamp()}`
    const member = await demo.actor(browser, `${name} (a member)`, '#38495e')
    const admin = await demo.actor(browser, 'e2e_admin (an admin)', '#2f6f8f')

    await demo.scenario('achievement-usergroup', [member, admin], async () => {
      await makeMember([member, admin], name, '', 'makes a member')
      await Promise.all([loginAs(member.page, name, 'blah'), loginAs(admin.page, 'e2e_admin', 'test123')])
      await Promise.all([member.page.goto('/'), admin.page.goto('/')]) // warm workers
      await stillToReach(member.page, 'Code Monkey')

      await demo.step(admin.page, `adds ${name} to edev in Simple Usergroup Editor`)
      await admin.page.goto('/title/simple+usergroup+editor')
      await demo.click(admin.page.locator('.simple-usergroup-editor__list a', { hasText: /^edev$/ }))
      await admin.page.locator('.simple-usergroup-editor__textarea').fill(name)
      await demo.click(admin.page.locator('.simple-usergroup-editor__button'))
      const message = admin.page.locator('.simple-usergroup-editor__message')
      await expect(message, 'the member is added').toHaveText(`Added: ${name}.`, { timeout: 10000 })
      await demo.show(message)

      await earnedByTheAction(member.page, ['Code Monkey'])
    }, { cleanup: () => removeMembers([member, admin], [name]) })
  })
})
