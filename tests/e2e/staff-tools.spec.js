const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Staff tools show for the people who can use them (#4874).
 *
 * - An admin's Silver Trinkets has its Admin Lookup, and it looks up a member's sanctity. Their
 *   Master Control lists Node Parameter Editor (admin-only) in its Admin section, and it opens.
 * - An editor's Master Control no longer lists Node Parameter Editor. A writeup's tools offer
 *   "Change author...", which opens Renunciation Chainsaw with the author filled in. Security
 *   Monitor and Costume Remover (editor tools) open for them.
 * - On a writeup, Writeup Tools (the gear) shows for its author, and for a member with a usergroup
 *   to post it to, but not for a member with nothing to do there.
 *
 * Users: root (admin) and genericeditor (editor), pw "blah", only viewing pages; Master Control is
 * already in both their sidebars. The writeup authors, and the two members, are throwaway
 * e2e_tmp_* members made and removed by tools/e2e-member.pl.
 * Watch: `./tools/e2e-demo.sh staff-tools`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const stamp = () => Date.now() % 1e5 // sign-in takes names up to 20 characters
const gear = (page) => page.locator('.writeup').first().getByTitle('Admin tools')

// A throwaway member with a writeup; returns its e2node id.
const writeupBy = async (actor, name) => {
  const made = await demo.shell(actor, `${MEMBER_TOOL} create ${name} --writeup`,
    `makes ${name}, who has a writeup`, { result: (o) => o.trim() })
  return JSON.parse(made.trim().split('\n').pop()).e2node
}
const removeMembers = (actors, names) => demo.shell(actors, `${MEMBER_TOOL} remove ${names.join(' ')}`,
  'removes the test members and their writeups', { result: (o) => o.trim().replace(/\n/g, ', ') })

test('an admin uses Silver Trinkets and Node Parameter Editor', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const admin = await demo.actor(browser, 'root (an admin)', '#38495e')
  const { page } = admin

  await demo.scenario('staff-tools-admin', [admin], async () => {
    await loginAs(page, 'root', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, 'opens Silver Trinkets and looks up genericeditor')
    await page.goto('/title/Silver%20Trinkets')
    const box = page.locator('.silver-trinkets__admin-box')
    await expect(box.getByText('Admin Lookup'), 'admins get the lookup').toBeVisible({ timeout: 10000 })
    await box.locator('.silver-trinkets__input').fill('genericeditor')
    await demo.click(box.locator('.silver-trinkets__submit-btn'))
    const result = page.locator('.silver-trinkets__result-box')
    await expect(result, 'and it answers').toContainText("genericeditor's sanctity:", { timeout: 10000 })
    await demo.show(result)

    await demo.step(page, 'follows Parameter Editor in Master Control')
    await page.goto('/')
    const link = page.locator('.admin-section-links__list a', { hasText: 'Parameter Editor' })
    await expect(link, 'listed in the Admin section').toHaveCount(1, { timeout: 10000 })
    const href = await link.getAttribute('href')
    expect(href, 'under its admin-only type').toMatch(/^\/node\/restricted_superdoc\//)
    await page.goto(href)
    const editor = page.locator('.node-parameter-editor').first()
    await expect(editor, 'and it opens').toBeVisible({ timeout: 10000 })
    await demo.show(editor)
  })
})

test('an editor uses Renunciation Chainsaw, Security Monitor and Costume Remover', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const editor = await demo.actor(browser, 'genericeditor (an editor)', '#2f6f8f')
  const { page } = editor
  const author = `e2e_tmp_eauth${stamp()}`

  await demo.scenario('staff-tools-editor', [editor], async () => {
    const e2node = await writeupBy(editor, author)
    await loginAs(page, 'genericeditor', 'blah')
    await page.goto('/') // warm worker, the way members arrive

    await demo.step(page, "looks through Master Control's CE section")
    const ce = page.locator('.ce-section-links')
    await expect(ce.getByText('Content Reports'), 'the CE section is there').toHaveCount(1, { timeout: 10000 })
    await expect(page.locator('a', { hasText: 'Parameter Editor' }), 'without Parameter Editor').toHaveCount(0)

    await demo.step(page, "opens a writeup's tools and follows Change author...")
    await page.goto(`/node/${e2node}`)
    await demo.click(gear(page))
    const change = page.getByRole('link', { name: 'Change author...' })
    await expect(change, 'offered to editors').toBeVisible({ timeout: 10000 })
    expect(await change.getAttribute('href'), 'under its editor type').toMatch(/^\/node\/oppressor_superdoc\//)
    await demo.click(change)
    const from = page.locator('.renunciation-chainsaw__input').first()
    await expect(from, 'Renunciation Chainsaw opens with the author filled in').toHaveValue(author, { timeout: 10000 })
    await demo.show(page.locator('.renunciation-chainsaw'))

    await demo.step(page, 'opens Security Monitor')
    await page.goto('/title/Security%20Monitor')
    const log = page.locator('.security-monitor')
    await expect(log.locator('.security-monitor__category-cell').first(), 'editors get the log').toBeVisible({ timeout: 10000 })
    await demo.show(log.locator('.security-monitor__categories'))

    await demo.step(page, 'opens Costume Remover')
    await page.goto('/title/Costume%20Remover')
    const form = page.locator('.costume-remover')
    await expect(form.locator('.costume-remover__input').first(), 'editors can use it').toBeVisible({ timeout: 10000 })
    await demo.show(form)
  }, { cleanup: () => removeMembers([editor], [author]) })
})

test('Writeup Tools shows for people who have something to do there', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const n = stamp()
  const names = { author: `e2e_tmp_wauth${n}`, grouped: `e2e_tmp_wgrp${n}`, plain: `e2e_tmp_wplain${n}` }
  const plain = await demo.actor(browser, `${names.plain} (a member)`, '#38495e')
  const grouped = await demo.actor(browser, `${names.grouped} (in a usergroup)`, '#2f6f8f')
  const author = await demo.actor(browser, `${names.author} (the author)`, '#6b4f8f')
  const all = [plain, grouped, author]

  await demo.scenario('staff-tools-writeup-gear', all, async () => {
    const e2node = await writeupBy(all, names.author)
    await demo.shell(all, `${MEMBER_TOOL} create ${names.grouped} --usergroup ironnoders2025 && ` +
      `${MEMBER_TOOL} create ${names.plain}`,
      'makes a member in a usergroup, and one in none', { result: () => 'done' })

    await Promise.all([
      loginAs(plain.page, names.plain, 'blah'),
      loginAs(grouped.page, names.grouped, 'blah'),
      loginAs(author.page, names.author, 'blah')
    ])
    await Promise.all(all.map((a) => a.page.goto('/'))) // warm workers

    await demo.step(author.page, 'opens their writeup')
    await author.page.goto(`/node/${e2node}`)
    await expect(gear(author.page), 'the author has Writeup Tools').toBeVisible({ timeout: 10000 })
    await demo.show(gear(author.page))

    await demo.step(grouped.page, 'opens the writeup and its Writeup Tools')
    await grouped.page.goto(`/node/${e2node}`)
    await expect(gear(grouped.page), 'a member with a usergroup has it').toBeVisible({ timeout: 10000 })
    await demo.click(gear(grouped.page))
    const post = grouped.page.getByRole('heading', { name: 'Post to Usergroup' })
    await expect(post, 'to post the writeup to their group').toBeVisible({ timeout: 10000 })
    await demo.show(post)

    await demo.step(plain.page, 'opens the writeup')
    const looked = plain.page.waitForResponse((r) => r.url().includes('/api/weblog/available'), { timeout: 10000 })
    await plain.page.goto(`/node/${e2node}`)
    const body = plain.page.locator('.writeup').first()
    await expect(body, 'the writeup is there').toContainText(`${names.author} writes`, { timeout: 10000 })
    expect((await (await looked).json()).groups, 'they have no usergroup to post to').toEqual([])
    await expect(gear(plain.page), 'with nothing to do in Writeup Tools, no gear').toHaveCount(0)
    await demo.show(body)
  }, { cleanup: () => removeMembers(all, Object.values(names)) })
})
