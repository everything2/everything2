const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A writeup published in an e2node that already has some goes after them (#5070).
 *
 * The member opens an e2node with two writeups by other people, writes their own in the page's
 * editor and publishes it. The page then shows the first two where they were, and theirs last.
 *
 * Users: three throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed afterwards.
 * Watch: `./tools/e2e-demo.sh writeup-order`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('a new writeup goes after the ones already there', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'a member', '#38495e')
  const { page } = member
  const n = Date.now() % 1e6
  const [first, second, third] = ['a', 'b', 'c'].map((letter) => `e2e_tmp_wo${letter}${n}`)

  const create = async (options, why) => JSON.parse((await demo.shell(member,
    `${MEMBER_TOOL} create ${options}`, why, { result: (o) => JSON.parse(o).name })).trim())

  const cleanup = async () => {
    await demo.shell(member, `${MEMBER_TOOL} remove ${third} ${second} ${first}`,
      'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })
  }

  await demo.scenario('writeup-order', [member], async () => {
    const one = await create(`${first} --writeup`, 'makes a member with a writeup')
    const two = await create(`${second} --writeup --on-e2node ${one.e2node}`, 'and another, with one in the same e2node')
    await create(third, 'and the member who writes the third')
    await loginAs(page, third, 'blah')

    const writeups = page.locator('.e2node-writeups article.writeup')
    const order = () => writeups.evaluateAll((all) => all.map((el) => el.id))
    const before = [`writeup_${one.writeup}`, `writeup_${two.writeup}`]

    await demo.step(page, 'opens an e2node that has two writeups')
    await page.goto(`/node/${one.e2node}`)
    await expect(writeups).toHaveCount(2, { timeout: 15000 })
    expect(await order()).toEqual(before)
    await demo.show(writeups.last())

    await demo.step(page, 'writes one too, and publishes it')
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })
    await editor.click()
    await page.keyboard.type('The third writeup here.')
    await page.locator('.inline-editor-publish-row select.inline-editor-select').first().selectOption({ label: 'thing' })
    const reply = page.waitForResponse((r) => /\/api\/drafts\/\d+\/publish/.test(r.url()), { timeout: 15000 })
    const landed = page.waitForURL((url) => url.pathname.startsWith('/title/'), { timeout: 15000 })
    await demo.click(page.locator('.inline-editor-publish-row').getByRole('button', { name: 'Publish' }))
    const id = (await reply).url().match(/drafts\/(\d+)/)[1] // the draft becomes the writeup
    await landed

    await demo.step(page, "theirs comes last, and the others haven't moved")
    await expect(writeups).toHaveCount(3, { timeout: 15000 })
    expect(await order()).toEqual([...before, `writeup_${id}`])
    await demo.show(writeups.last())
  }, { cleanup })
})
