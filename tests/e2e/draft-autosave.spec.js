/**
 * A writeup typed on an e2node saves itself as a draft, all of it, on a slow connection too.
 *
 * The draft is made from the first letter typed. Here the server's reply to that is held back
 * until after the member has finished typing and the autosave has come due, and what they typed
 * still has to be there when they come back.
 */
const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

test.setTimeout(demo.DEMO ? 180000 : 90000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

test('everything typed before the first save finishes is kept', async ({ browser }) => {
  const stamp = String(Date.now()).slice(-5)
  const names = [`e2e_tmp_dsa${stamp}`, `e2e_tmp_dsb${stamp}`]
  const text = `Half an idea on a slow train, number ${stamp}.`
  const author = await demo.actor(browser, 'the author', '#38495e')
  const { page } = author

  const cleanup = () => demo.shell(author, `${MEMBER_TOOL} remove ${names.join(' ')}`,
    'removes the test members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })

  await demo.scenario('draft-autosave', [author], async () => {
    const out = await demo.shell(author, `${MEMBER_TOOL} create ${names[0]} && ${MEMBER_TOOL} create ${names[1]} --writeup`,
      'makes two members; the second has a writeup on an e2node', { result: (o) => `${o.trim().split('\n').length} members` })
    const { e2node } = JSON.parse(out.trim().split('\n')[1])
    await loginAs(page, names[0], 'blah')
    await page.goto('/') // a warm worker

    await demo.note(author, 'A slow connection', 'the reply to the first save takes 5 seconds')
    await page.route((url) => url.pathname === '/api/drafts', async (route) => {
      if (route.request().method() !== 'POST') return route.continue()
      const response = await route.fetch()
      await new Promise((resolve) => setTimeout(resolve, 5000))
      return route.fulfill({ response })
    })

    await demo.step(page, 'types a writeup and stops')
    await page.goto(`/node/${e2node}`)
    const editor = page.locator('.inline-editor .ProseMirror')
    await editor.waitFor({ timeout: 15000 })
    const made = page.waitForResponse((r) => new URL(r.url()).pathname === '/api/drafts' && r.request().method() === 'POST', { timeout: 20000 })
    await editor.click()
    await page.keyboard.type(text)
    const draftId = (await (await made).json()).draft.node_id
    await expect(page.locator('.inline-editor')).toContainText('All changes saved', { timeout: 10000 })
    await demo.show(page.locator('.inline-editor'))

    await demo.step(page, 'opens the draft later: all of it is there')
    await page.goto(`/node/${draftId}`)
    const saved = page.getByText(text)
    await expect(saved).toBeVisible({ timeout: 10000 })
    await demo.show(saved)
  }, { cleanup })
})
