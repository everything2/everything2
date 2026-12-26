/**
 * The writeup editor is only downloaded by people who write.
 *
 * A guest reads an e2node and a writeup and never gets it. A member gets it on an e2node, types a
 * writeup there (switching between Rich and HTML), then edits a writeup and a draft. If it can't be
 * downloaded the page says so and offers to try again. While it is on its way a placeholder of the
 * same size holds its place.
 *
 * Watch: `./tools/e2e-demo.sh lazy-editor` (E2E_DEMO_DEVICE=mobile for a phone).
 */
const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const EDITOR_FILE = '**/react/writeup-editor.bundle.js'
// A module of the editor's in a script, as a development build writes it
const EDITOR_MODULE = /^\/\*{3}\/ "[^"]*node_modules\/(@tiptap|prosemirror-)/m

/** Notes which of the site's scripts a page downloads; editor() gives the ones with the editor in them */
function watchScripts(page) {
  const scripts = []
  page.on('response', (response) => {
    const { pathname } = new URL(response.url())
    if (pathname.startsWith('/react/')) scripts.push({ pathname, body: response.text().catch(() => '') })
  })
  return {
    all: () => scripts.map((s) => s.pathname),
    editor: async () => {
      const found = []
      for (const { pathname, body } of scripts) if (EDITOR_MODULE.test(await body)) found.push(pathname)
      return found
    }
  }
}

/** A writer with a writeup of their own, and a second member's writeup on an e2node they can add to */
async function makeMembers(actor, tag) {
  const stamp = String(Date.now()).slice(-5)
  const names = [`e2e_tmp_${tag}a${stamp}`, `e2e_tmp_${tag}b${stamp}`]
  const out = await demo.shell(actor, names.map((n) => `${MEMBER_TOOL} create ${n} --writeup`).join(' && '),
    'makes two members, each with a writeup on an e2node', { result: (o) => `${o.trim().split('\n').length} members` })
  const [writer, other] = out.trim().split('\n').map((line) => JSON.parse(line))
  return { writer, other, stamp, remove: () => demo.shell(actor, `${MEMBER_TOOL} remove ${names.join(' ')}`,
    'removes the test members and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') }) }
}

const richText = (page) => page.locator('.inline-editor .ProseMirror')
const saved = (page) => expect(page.locator('.inline-editor .inline-editor-status')).toContainText('All changes saved', { timeout: 15000 })

async function typeAtEnd(page, text) {
  await richText(page).click()
  await page.keyboard.press('Control+End')
  await page.keyboard.type(text)
}

test('guests read without the editor; a member writes with it', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 120000)
  const reader = await demo.actor(browser, 'a guest, then a member', '#38495e')
  const { page } = reader
  const scripts = watchScripts(page)
  let members

  await demo.scenario('lazy-editor', [reader], async () => {
    members = await makeMembers(reader, 'le')
    const { writer, other, stamp } = members
    const typed = `Typed on the e2node ${stamp}.`
    const toWriteup = `Added to the writeup ${stamp}.`
    const toDraft = `Added to the draft ${stamp}.`

    await page.goto('/') // a warm worker
    for (const [what, id] of [['an e2node', other.e2node], ['a writeup', other.writeup]]) {
      await demo.step(page, `a guest reads ${what}`)
      await page.goto(`/node/${id}`)
      const writeup = page.locator(`#writeup_${other.writeup}, .writeup-main-content`).first()
      await expect(writeup).toBeVisible({ timeout: 10000 })
      await page.waitForTimeout(1500) // anything fetched once the page is up
      await demo.show(writeup)
    }
    expect(scripts.all()).toContain('/react/main.bundle.js')
    expect(await scripts.editor(), 'a guest downloads no part of the editor').toEqual([])
    await demo.note(reader, 'No part of the editor was downloaded', `${new Set(scripts.all()).size} scripts, none of them the editor`)

    await demo.step(page, 'signs in')
    await loginAs(page, writer.name, 'blah')

    await demo.step(page, 'opens an e2node: the editor is there')
    await page.goto(`/node/${other.e2node}`)
    await richText(page).waitFor({ timeout: 15000 })
    expect(await scripts.editor(), 'the member downloads it').not.toHaveLength(0)
    await expect(page.locator('.editor-menubar').getByTitle('Bold (Ctrl+B)')).toBeVisible()

    await demo.step(page, 'types a writeup')
    const made = page.waitForResponse((r) => new URL(r.url()).pathname === '/api/drafts' && r.request().method() === 'POST', { timeout: 20000 })
    await typeAtEnd(page, typed)
    const draftId = (await (await made).json()).draft.node_id
    await saved(page)
    await demo.show(richText(page))

    await demo.step(page, 'switches to HTML and back')
    const toggle = page.locator('.inline-editor .e2-mode-toggle')
    await demo.click(toggle)
    const textarea = page.getByLabel('Writeup content (HTML)')
    await expect(textarea).toHaveValue(new RegExp(`<p>${typed}</p>`))
    await demo.show(textarea)
    await demo.click(toggle)
    await expect(richText(page)).toContainText(typed)

    await demo.step(page, 'opens a writeup of their own and edits it')
    await page.goto(`/node/${writer.writeup}`)
    await demo.click(page.getByTitle('Edit your writeup'))
    await typeAtEnd(page, toWriteup)
    await demo.click(page.getByRole('button', { name: 'Update' }))
    await expect(richText(page)).toBeHidden({ timeout: 10000 })
    await page.reload()
    await expect(page.getByText(toWriteup)).toBeVisible({ timeout: 10000 })
    await demo.show(page.getByText(toWriteup))

    await demo.step(page, 'opens the draft from before and edits it')
    await page.goto(`/node/${draftId}`)
    await expect(page.getByText(typed)).toBeVisible({ timeout: 10000 })
    await demo.click(page.getByTitle('Edit your draft'))
    await expect(richText(page)).toContainText(typed, { timeout: 15000 })
    const autosaved = page.waitForResponse((r) => new URL(r.url()).pathname === `/api/drafts/${draftId}` && r.request().method() === 'POST', { timeout: 15000 })
    await typeAtEnd(page, ` ${toDraft}`)
    await autosaved
    await saved(page)
    await page.goto(`/node/${draftId}`)
    const both = page.getByText(`${typed} ${toDraft}`)
    await expect(both).toBeVisible({ timeout: 10000 })
    await demo.show(both)
  }, { cleanup: () => members && members.remove() })
})

test('says so when the editor cannot be downloaded, and gets it on another try', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const writer = await demo.actor(browser, 'a member', '#38495e')
  const { page } = writer
  let members

  await demo.scenario('lazy-editor-retry', [writer], async () => {
    members = await makeMembers(writer, 'lr')
    await loginAs(page, members.writer.name, 'blah')

    await demo.note(writer, 'The connection drops', 'the editor can’t be downloaded')
    await page.route(EDITOR_FILE, (route) => route.abort('internetdisconnected'))
    await demo.step(page, 'opens an e2node on a bad connection')
    await page.goto(`/node/${members.other.e2node}`)
    const problem = page.getByRole('alert')
    await expect(problem).toContainText("The editor couldn't be loaded. Check your connection and try again.", { timeout: 15000 })
    await expect(page.locator(`#writeup_${members.other.writeup}`)).toBeVisible() // the rest of the page is fine
    await demo.show(problem)

    await demo.note(writer, 'The connection is back')
    await page.unroute(EDITOR_FILE)
    await demo.step(page, 'clicks Try again')
    await demo.click(page.getByRole('button', { name: 'Try again' }))
    await typeAtEnd(page, 'It works now.')
    await saved(page)
    await demo.show(richText(page))
  }, { cleanup: () => members && members.remove() })
})

for (const device of ['desktop', 'mobile']) {
  test(`the page does not jump when the editor arrives (${device})`, async ({ browser }) => {
    test.setTimeout(90000)
    const writer = await demo.actor(browser, 'a member', '#38495e', { device })
    const { page } = writer
    const members = await makeMembers(writer, `lj${device[0]}`)
    try {
      await loginAs(page, members.writer.name, 'blah')
      const title = await page.request.get(`/api/nodes/${members.other.e2node}`).then((r) => r.json()).then((n) => n.title)
      const paragraph = '<p>A paragraph from last time, long enough to take more than one line on a phone and maybe on a desk.</p>'
      for (const doctext of ['', paragraph.repeat(12)]) {
        // A draft with the e2node's title is what its editor opens with
        if (doctext) expect((await (await page.request.post('/api/drafts', { data: { title, doctext } })).json()).success).toBeTruthy()

        let arrive
        const held = new Promise((resolve) => { arrive = resolve })
        await page.route(EDITOR_FILE, async (route) => { await held; await route.continue() })
        await page.goto(`/node/${members.other.e2node}`, { waitUntil: 'commit' })
        const box = page.locator('.inline-editor')
        await expect(page.getByText('Loading the editor...')).toBeVisible({ timeout: 15000 })
        await page.waitForTimeout(1500) // the sidebar settles
        const before = (await box.boundingBox()).height

        arrive()
        await richText(page).waitFor({ timeout: 15000 })
        await expect(page.locator('.inline-editor .editor-menubar')).toBeVisible()
        await expect(page.locator('.inline-editor .inline-editor-status')).not.toContainText('Loading')
        const after = (await box.boundingBox()).height
        // The same words in the same boxes: the same height, give or take rounding
        expect(Math.abs(after - before), `${doctext ? 'a long draft' : 'empty'}: ${before} -> ${after}`).toBeLessThan(5)
        await page.unroute(EDITOR_FILE)
      }
    } finally {
      await members.remove()
      await writer.ctx.close()
    }
  })
}
