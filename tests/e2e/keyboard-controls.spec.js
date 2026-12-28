const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs, loginAsE2EEditor } = require('./fixtures/auth')

/**
 * Things that used to need a mouse work with Tab, Enter and Space (#5056): the arrows on sidebar
 * sections, the drafts on the Drafts page, the Rich / HTML switch and the C! count on a writeup.
 * Nothing here is clicked after signing in.
 *
 * User: a throwaway e2e_tmp_* member, made and removed by tools/e2e-member.pl (pw "blah").
 * The writeup is the seeds' "good poetry", which has C!s. The last test is e2e_editor looking at
 * the Editor Tools.
 * Watch: `./tools/e2e-demo.sh keyboard-controls`.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const READTHIS = 1157024

// Tab until this has the focus, as someone without a mouse would
const tabTo = async (page, target, most = 150) => {
  await expect(target).toBeVisible({ timeout: 10000 })
  for (let i = 0; i < most; i++) {
    if (await target.evaluate((el) => el === document.activeElement)) return
    await page.keyboard.press('Tab')
  }
  throw new Error(`Tab never reached it in ${most} presses`)
}

test('sidebar sections, drafts and C!s from the keyboard', async ({ browser }) => {
  const member = await demo.actor(browser, 'a member with no mouse', '#38495e', { device: 'desktop' })
  const { page } = member
  const name = `e2e_tmp_key${Date.now() % 1e5}`
  const title = `Written without a mouse ${Date.now()}`
  const cleanup = () => demo.shell(member, `${MEMBER_TOOL} remove ${name}`, 'removes the test member', { result: (o) => o.trim() })

  await demo.scenario('keyboard-controls', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name} --var nodelets=${READTHIS}`, 'makes a member', { result: () => '1 member' })
    await loginAs(page, name, 'blah')
    await page.goto('/')

    const section = page.locator('#rtnsection_cwu')
    const arrow = section.locator('.nodelet-section__toggle')
    const inSection = () => section.locator('.sectioncontent').evaluate((el) => el.contains(document.activeElement))
    await tabTo(page, arrow)
    await expect(arrow).toHaveAttribute('aria-expanded', 'true')
    await demo.step(page, 'presses Tab until the arrow on Cool Writeups is lit')
    await demo.show(section.locator('.sectionheading'))
    await page.keyboard.press('Tab')
    expect(await inSection(), 'Tab goes into an open section').toBe(true)
    await page.keyboard.press('Shift+Tab')

    await demo.step(page, 'presses Enter: the section closes')
    await page.keyboard.press('Enter')
    await expect(arrow).toHaveAttribute('aria-expanded', 'false')
    await expect(section.locator('li').first()).toBeHidden()
    await demo.show(section.locator('.sectionheading'))
    await page.keyboard.press('Tab')
    expect(await inSection(), 'and past a closed one').toBe(false)
    await page.keyboard.press('Shift+Tab')
    await demo.step(page, 'presses Space: it opens again')
    await page.keyboard.press('Space')
    await expect(section.locator('li').first()).toBeVisible()
    await demo.show(section.locator('li').first())

    const made = await page.evaluate(async (title) => (await fetch('/api/drafts', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ title, doctext: '<p>All of this was typed.</p>' })
    })).json(), title)
    expect(made.success, JSON.stringify(made)).toBeTruthy()
    await page.goto('/title/Drafts')
    const draft = page.locator('.editor-beta-draft-card-body', { hasText: title })
    await tabTo(page, draft)
    await demo.step(page, 'goes to a draft on the Drafts page and presses Enter')
    await demo.show(draft)
    await page.keyboard.press('Enter')
    const editor = page.locator('.ProseMirror')
    await expect(editor).toContainText('All of this was typed.', { timeout: 10000 })
    await demo.show(editor)

    const modes = page.locator('.e2-mode-toggle')
    await tabTo(page, modes)
    await demo.step(page, 'goes to the Rich / HTML switch and presses Space')
    await page.keyboard.press('Space')
    const html = page.locator('textarea', { hasText: '<p>All of this was typed.</p>' })
    await expect(html).toBeVisible({ timeout: 10000 })
    await demo.show(html)

    await page.goto('/title/good+poetry')
    const cools = page.locator('.writeup-cool-tooltip-trigger').first()
    await tabTo(page, cools, 300)
    await demo.step(page, 'on a writeup, goes to its C! count and presses Enter')
    await page.keyboard.press('Enter')
    const names = page.locator('.writeup-cool-tooltip')
    await expect(names.locator('a').first()).toBeFocused({ timeout: 10000 })
    await demo.show(names)
    await page.keyboard.press('Escape')
    await expect(names).toHaveCount(0)
    await expect(cools).toBeFocused()
  }, { cleanup })
})

test("the Editor Tools' text boxes stay inside the window", async ({ browser }) => {
  const editor = await demo.actor(browser, 'e2e_editor', '#2f6f8f')
  const { page } = editor
  await demo.scenario('editor-tools-boxes', [editor], async () => {
    await loginAsE2EEditor(page)
    await page.goto('/title/good+poetry')
    await demo.click(page.getByRole('button', { name: /Editor Tools/i }).first())
    const panel = page.locator('.e2node-tools-panel')
    const box = panel.locator('input[type="text"]').first()
    await expect(box).toBeVisible({ timeout: 10000 })
    await demo.step(page, 'opens the Editor Tools on an e2node')
    const room = await panel.evaluate((el) => {
      const right = el.getBoundingClientRect().left + el.clientLeft + el.clientWidth - parseFloat(getComputedStyle(el).paddingRight)
      return right - el.querySelector('input[type="text"]').getBoundingClientRect().right
    })
    expect(room, 'the box ends at the margin').toBeGreaterThanOrEqual(-0.5)
    await demo.show(box)
  })
})
