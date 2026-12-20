const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Your Insured Writeups lists the writeups an editor insured, and nothing else.
 *
 * An editor publishes a writeup of their own: it isn't in their Insured Writeups. They insure a
 * member's writeup from its Admin tools: now it's there. They uninsure it: it's gone again.
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah"): a member
 * with one writeup, and a Content Editor. The editor's own draft is made and published through the
 * drafts API.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test("an editor's Insured Writeups lists what they insured", async ({ browser }) => {
  const editor = await demo.actor(browser, 'an editor', '#2f6f8f')
  const { page } = editor
  const n = Date.now() % 1e5
  const names = { author: `e2e_tmp_inau${n}`, editor: `e2e_tmp_ined${n}` }
  let made

  const cleanup = () => demo.shell(editor, `${MEMBER_TOOL} remove ${names.editor} ${names.author}`,
    'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })

  const openList = async () => {
    await page.goto('/title/Your%20Insured%20Writeups')
    const total = page.locator('.your-insured-writeups__total')
    await expect(total).toBeVisible({ timeout: 10000 })
    return { total, list: page.locator('.document ol') }
  }
  const toggleInsurance = async (button) => {
    await page.goto(`/node/${made.e2node}`)
    const writeup = page.locator(`#writeup_${made.writeup}`)
    await expect(writeup).toBeVisible({ timeout: 10000 })
    await demo.click(writeup.getByTitle('Admin tools'))
    const done = page.waitForResponse((r) => r.url().includes(`/api/admin/writeup/${made.writeup}/insure`), { timeout: 10000 })
    await demo.click(page.getByRole('button', { name: button }))
    return (await done).json()
  }

  await demo.scenario('insured-writeups', [editor], async () => {
    const out = await demo.shell(editor,
      `${MEMBER_TOOL} create ${names.author} --writeup && ${MEMBER_TOOL} create ${names.editor} --usergroup "Content Editors"`,
      'makes a member with a writeup, and an editor', { result: (o) => o.trim().split('\n').length + ' members' })
    made = JSON.parse(out.trim().split('\n')[0])
    expect(made.writeup, 'the member has a writeup').toBeTruthy()

    await loginAs(page, names.editor, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    // 1. The editor publishes a writeup of their own.
    await demo.step(page, 'publishes a writeup of their own')
    const created = await (await page.request.post('/api/drafts',
      { data: { title: `My own writeup ${n}`, doctext: '<p>Something I wrote myself.</p>' } })).json()
    expect(created.success, 'they write a draft').toBeTruthy()
    const published = await (await page.request.post(`/api/drafts/${created.draft.node_id}/publish`,
      { data: { parent_e2node: made.e2node, wrtype_writeuptype: made.wrtype } })).json()
    expect(published.success, `they publish it: ${JSON.stringify(published)}`).toBeTruthy()
    await demo.note(editor, 'The editor published a writeup of their own',
      'Written and published through the drafts API, onto the member\'s e2node.')

    await demo.step(page, 'opens Your Insured Writeups')
    let view = await openList()
    await expect(view.total, "their own writeup isn't there").toContainText('Total: 0 insured writeups')
    await demo.show(view.total)

    // 2. They insure the member's writeup.
    await demo.step(page, "insures the member's writeup from its Admin tools")
    expect((await toggleInsurance('Insure writeup')).action, 'it is insured').toBe('insured')

    await demo.step(page, 'opens Your Insured Writeups again')
    view = await openList()
    await expect(view.list, "the member's writeup is listed").toContainText(`${names.author} writes`, { timeout: 10000 })
    await expect(view.total).toContainText('Total: 1 insured writeup')
    await demo.show(view.list)

    // 3. They uninsure it.
    await demo.step(page, 'uninsures it')
    expect((await toggleInsurance('Uninsure writeup')).action, 'it is uninsured').toBe('uninsured')

    await demo.step(page, 'opens Your Insured Writeups once more')
    view = await openList()
    await expect(view.total, 'the list is empty again').toContainText('Total: 0 insured writeups')
    await demo.show(view.total)
  }, { cleanup })
})
