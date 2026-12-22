const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * An e2node lists the drafts attached to it, to whoever may read them.
 *
 * One member starts a writeup on an e2node and leaves it as a draft. Another member, opening the
 * same e2node, sees nothing of it while it's private. The first makes it findable: now the second
 * has "1 draft for this node" under the writeups, unfolds it, and reads the draft.
 *
 * Users: throwaway e2e_tmp_* members (tools/e2e-member.pl, pw "blah"), removed afterwards.
 * Watch: `./tools/e2e-demo.sh attached-drafts` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('an e2node lists its drafts to members who may read them', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const author = await demo.actor(browser, 'the author', '#38495e')
  const reader = await demo.actor(browser, 'another member', '#2f6f8f')
  const n = Date.now() % 1e5
  const names = { author: `e2e_tmp_adw${n}`, reader: `e2e_tmp_adr${n}` }
  const text = `Half an idea about this, number ${n}.`

  const cleanup = () => demo.shell([author, reader], `${MEMBER_TOOL} remove ${names.author} ${names.reader}`,
    'removes the test members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })
  const list = reader.page.locator('details.e2node-drafts')

  await demo.scenario('attached-drafts', [author, reader], async () => {
    const out = await demo.shell([author, reader],
      `${MEMBER_TOOL} create ${names.author} && ${MEMBER_TOOL} create ${names.reader} --writeup`,
      'makes two members; the second has a writeup on an e2node', { result: (o) => `${o.trim().split('\n').length} members` })
    const { e2node, writeup } = JSON.parse(out.trim().split('\n')[1])
    await Promise.all([loginAs(author.page, names.author, 'blah'), loginAs(reader.page, names.reader, 'blah')])
    await Promise.all([author.page.goto('/'), reader.page.goto('/')]) // warm workers

    await demo.step(author.page, 'starts a writeup on the e2node; it saves itself as a draft')
    await author.page.goto(`/node/${e2node}`)
    const editor = author.page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })
    const made = author.page.waitForResponse((r) => new URL(r.url()).pathname === '/api/drafts' && r.request().method() === 'POST', { timeout: 20000 })
    await editor.click()
    await author.page.keyboard.type(text)
    const draftId = (await (await made).json()).draft.node_id
    // The first save has only the first letters; wait for the one with everything
    await expect.poll(async () => (await (await author.page.request.get(`/api/drafts/${draftId}`)).json()).draft?.doctext,
      { timeout: 15000 }).toContain(text)
    await demo.show(author.page.locator('.inline-editor'))

    await demo.step(reader.page, 'opens the same e2node: the draft is private, so nothing about it')
    await reader.page.goto(`/node/${e2node}`)
    const article = reader.page.locator(`article#writeup_${writeup}`)
    await expect(article).toBeVisible({ timeout: 10000 })
    await expect(list).toHaveCount(0)
    await demo.show(article)

    await demo.step(author.page, 'opens the draft and makes it findable')
    const status = await (await author.page.request.post(`/api/drafts/${draftId}`, { data: { status: 'findable' } })).json()
    expect(status.success, 'it is findable').toBeTruthy()
    await author.page.goto(`/node/${draftId}`)
    await expect(author.page.locator('.draft-page')).toContainText(text, { timeout: 10000 })
    await demo.show(author.page.locator('.draft-page').getByText(text).first())

    await demo.step(reader.page, 'reloads the e2node')
    await reader.page.reload()
    await expect(list, 'it is listed, folded away').toContainText('1 draft for this node', { timeout: 10000 })
    await demo.click(list.locator('summary'))
    const entry = list.locator('li')
    await expect(entry).toContainText(`by ${names.author} (findable)`)
    await demo.show(entry)

    await demo.step(reader.page, 'opens the draft')
    await demo.click(entry.locator('a').first())
    const body = reader.page.locator('.draft-page').getByText(text).first()
    await expect(body, 'and reads it').toBeVisible({ timeout: 10000 })
    await demo.show(body)
  }, { cleanup })
})
