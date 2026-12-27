const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Every dialog on the site works from the keyboard (#4584): opening one puts the focus inside, Tab
 * stays inside, Escape closes it and the focus goes back to where it was.
 *
 *   - "Delete Draft?": Tab goes round its two buttons, and Escape deletes nothing;
 *   - a message to a writer: Escape leaves a half-written message alone, and closes an empty one;
 *   - the editor's link dialog: after "Insert Link" the typing goes on in the text;
 *   - phones: the inbox drawer, and a message opened on top of it.
 *
 * Users: throwaway e2e_tmp_* members (tools/e2e-member.pl), one of whom has a writeup.
 * Watch: `./tools/e2e-demo.sh dialogs-keyboard` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'

// Where the focus is: the dialog's name and what has it, or null when it's outside every dialog
const focus = (page) => page.evaluate(() => {
  const el = document.activeElement
  const dialog = el.closest('[role="dialog"]')
  return dialog && { dialog: dialog.getAttribute('aria-label'), on: el === dialog ? 'the dialog' : (el.textContent.trim() || el.placeholder || el.tagName) }
})

const focusIsIn = (page, dialog) => expect.poll(async () => (await focus(page))?.dialog, { timeout: 10000 }).toBe(dialog)

test('dialogs work from the keyboard', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 120000)
  const n = Date.now() % 1e6
  const name = `e2e_tmp_key${n}`
  const writer = `e2e_tmp_wri${n}`
  const member = await demo.actor(browser, 'a member, keyboard only', '#2f6f8f')
  const { page } = member
  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name} ${writer}`, 'removes the members and what they made', { result: (o) => o.trim() })

  await demo.scenario('dialogs-keyboard', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a member', { result: () => name })
    const { writeup } = JSON.parse((await demo.shell(member, `${MEMBER_TOOL} create ${writer} --writeup`, 'makes a writer with a writeup', { result: () => writer })).trim().split('\n').pop())
    await loginAs(page, name, 'blah')
    const { draft } = await (await page.request.post('/api/drafts', { data: { title: `Soup notes ${n}`, doctext: '<p>More salt.</p>' } })).json()

    // 1. A question
    const deletes = []
    page.on('request', (r) => { if (r.method() === 'DELETE') deletes.push(r.url()) })
    await page.goto(`/node/${draft.node_id}`)
    const del = page.getByTitle('Delete this draft')
    await demo.step(page, 'presses Enter on Delete: the focus moves into the dialog')
    await demo.show(del)
    await del.focus()
    await page.keyboard.press('Enter')
    await focusIsIn(page, 'Delete Draft')
    await demo.show(page.getByRole('dialog'))
    await demo.step(page, 'presses Tab: only Cancel and Delete, round and round')
    const seen = []
    for (let i = 0; i < 5; i++) {
      await page.keyboard.press('Tab')
      seen.push((await focus(page))?.on)
      if (demo.DEMO) await page.waitForTimeout(500)
    }
    expect(seen).toEqual(['Cancel', 'Delete', 'Cancel', 'Delete', 'Cancel'])
    await page.keyboard.press('Shift+Tab')
    expect((await focus(page))?.on).toBe('Delete')
    await demo.step(page, 'presses Escape: it closes, and Delete has the focus again')
    await page.keyboard.press('Escape')
    await expect(page.getByRole('dialog')).toHaveCount(0)
    await expect(del).toBeFocused()
    expect(deletes, 'nothing was deleted').toEqual([])
    await demo.show(del)

    // 2. A message
    await page.goto(`/node/${writeup}`)
    const envelope = page.getByTitle(`Message ${writer}`).locator('visible=true').first()
    await demo.step(page, 'opens a message to the writer and starts it')
    await demo.show(envelope)
    await envelope.focus()
    await page.keyboard.press('Enter')
    const text = page.locator('#message-modal-compose-textarea')
    await expect(text).toBeFocused({ timeout: 10000 })
    const written = await text.inputValue()
    await page.keyboard.type('I loved')
    await demo.step(page, 'presses Escape by accident: the message is still there')
    await page.keyboard.press('Escape')
    await expect(text).toHaveValue(`${written}I loved`)
    await demo.show(text)
    await demo.step(page, 'takes the words out and presses Escape: now it closes')
    for (let i = 0; i < 'I loved'.length; i++) await page.keyboard.press('Backspace')
    await page.keyboard.press('Escape')
    await expect(page.getByRole('dialog')).toHaveCount(0)
    await expect(envelope).toBeFocused()
    await demo.show(envelope)

    // 3. The editor's link dialog
    await page.goto('/title/Drafts')
    const editor = page.locator('.editor-beta-main .ProseMirror, .ProseMirror').first()
    await expect(editor).toBeVisible({ timeout: 20000 })
    await demo.step(page, 'adds a link while writing, and goes on typing')
    await editor.click()
    await page.keyboard.type('Ask ')
    const link = page.getByTitle('Insert E2 Link (Ctrl+K)')
    await link.focus()
    await page.keyboard.press('Enter')
    await focusIsIn(page, 'Insert E2 Link')
    await page.keyboard.type('Everything')
    await demo.show(page.getByRole('dialog'))
    await page.keyboard.press('Tab')
    await page.keyboard.press('Enter')
    await expect(page.getByRole('dialog')).toHaveCount(0)
    await expect(editor).toBeFocused()
    await page.keyboard.type(' about soup')
    await expect(editor).toHaveText(/^Ask Everything about soup$/)
    await expect(editor.locator('e2link'), 'only the title is the link').toHaveText('Everything')
    await demo.show(editor)

    // 4. Phone drawers
    const inbox = page.locator('.mobile-bottom-nav').getByRole('button', { name: /Inbox/ })
    if (await inbox.isVisible()) {
      await demo.step(page, 'opens the inbox drawer, then a new message on top of it')
      await inbox.focus()
      await page.keyboard.press('Enter')
      await focusIsIn(page, 'Messages')
      await demo.show(page.getByRole('dialog'))
      const compose = page.getByRole('button', { name: 'Compose new message' })
      await compose.focus()
      await page.keyboard.press('Enter')
      await focusIsIn(page, 'New Message')
      await demo.step(page, 'Escape closes the message, Escape again the drawer')
      await expect(page.getByPlaceholder('Username or usergroup name')).toBeFocused()
      await page.keyboard.press('Escape')
      await expect(page.getByRole('dialog', { name: 'New Message' })).toHaveCount(0)
      await expect(compose).toBeFocused()
      await demo.show(page.getByRole('dialog', { name: 'Messages' }))
      await page.keyboard.press('Escape')
      await expect(page.getByRole('dialog')).toHaveCount(0)
      await expect(inbox).toBeFocused()
      await demo.show(inbox)
    }
  }, { cleanup })
})
