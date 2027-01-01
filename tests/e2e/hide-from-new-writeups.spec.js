const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')
const { answerDialog } = require('./fixtures/dialog')
const { createWriteup } = require('./fixtures/content')

/**
 * The eye in New Writeups: an editor hides a writeup from the list, and shows it again.
 *
 * It asks first, and the eye changes without a reload. The member who wrote it finds it gone from their own
 * New Writeups, and back after. The "(h?)" on 25 asks the same. When the server can't be reached the dialog
 * says so and the eye stays as it was.
 *
 * Users: a throwaway editor and member (tools/e2e-member.pl, pw "blah"), removed after with all they wrote.
 * Desktop: phones have no New Writeups nodelet.
 * Watch: `./tools/e2e-demo.sh hide-from-new-writeups`.
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const NEW_WRITEUPS = 263

test('an editor hides a writeup from New Writeups, and shows it again', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const editor = await demo.actor(browser, 'an editor', '#38495e', { device: 'desktop' })
  const member = await demo.actor(browser, 'the member who wrote it', '#2f6f8f', { device: 'desktop' })
  const both = [editor, member]
  const n = Date.now() % 1e6
  const names = [`e2e_tmp_hwe${n}`, `e2e_tmp_hwm${n}`]
  const title = `Kettles of ${n}`

  const cleanup = async () => {
    await demo.shell(both, `${MEMBER_TOOL} remove ${names.join(' ')}`,
      'removes both and everything they wrote', { result: (o) => o.trim().replace(/\n/g, ', ') })
    await demo.shell(both, `${PERL} 'initEverything("everything"); my $e = $DB->getNode("${title}", "e2node"); $DB->nukeNode($e, -1, 1, 1) if $e; Everything::Node::writeup->refresh_new_writeups; print "removed"'`,
      'removes the e2node', { result: (o) => o.trim() })
  }

  await demo.scenario('hide-from-new-writeups', both, async () => {
    await demo.shell(both, `${MEMBER_TOOL} create ${names[0]} --usergroup "Content Editors" && ${MEMBER_TOOL} create ${names[1]}`,
      'makes an editor and a member', { result: () => names.join(', ') })
    await Promise.all([loginAs(editor.page, names[0], 'blah'), loginAs(member.page, names[1], 'blah')])
    for (const { page } of both) {
      const saved = await page.request.post('/api/nodelets', { data: { nodelet_ids: [NEW_WRITEUPS] } })
      expect((await saved.json()).success, 'New Writeups is in the sidebar').toBeTruthy()
    }
    await createWriteup(member.page, { title, doctext: '<p>The blue one whistles in B flat.</p>' })
    await Promise.all(both.map(({ page }) => page.goto('/')))

    const row = ({ page }) => page.locator('#new_writeups .newwriteups__list li', { hasText: title })
    const hide = row(editor).getByTitle('Hide from New Writeups')
    const unhide = row(editor).getByTitle('Show in New Writeups')
    await expect(row(member)).toBeVisible({ timeout: 10000 })
    await expect(row(member).getByRole('button'), 'only editors have the eye').toHaveCount(0)
    await demo.show(row(member))

    await demo.step(editor.page, 'clicks the eye next to it')
    await demo.click(hide)
    const dialog = editor.page.getByRole('dialog', { name: 'Hide from New Writeups' })
    await expect(dialog).toContainText(`${title} by ${names[1]} won't be listed in New Writeups any more`)
    await demo.show(dialog)
    await editor.page.route('**/api/hidewriteups/**', (route) => route.abort())
    await demo.step(editor.page, 'confirms, but the connection drops')
    await demo.click(dialog.getByRole('button', { name: 'Hide', exact: true }))
    await expect(dialog.getByRole('alert')).toContainText("That didn't work", { timeout: 10000 })
    await demo.show(dialog.getByRole('alert'))
    await expect(hide, 'the eye is as it was').toHaveCount(1)
    await editor.page.unroute('**/api/hidewriteups/**')

    await demo.step(editor.page, 'tries again: the eye changes, without a reload')
    await answerDialog(editor.page, 'Hide from New Writeups', 'Hide')
    await expect(unhide).toBeVisible({ timeout: 10000 })
    await demo.show(unhide)

    await demo.step(member.page, 'reloads: it has gone from New Writeups')
    await member.page.reload()
    await expect(member.page.locator('#new_writeups .newwriteups__list li').first(), 'the list has loaded').toBeVisible({ timeout: 10000 })
    await expect(row(member)).toHaveCount(0)
    await demo.show(member.page.locator('#new_writeups'))

    await demo.step(editor.page, 'opens 25, and shows it again from there')
    await editor.page.goto('/title/25')
    const line = editor.page.locator('.nodelist__row', { hasText: title })
    await demo.click(line.getByText('(un-h!)'))
    await demo.show(editor.page.getByRole('dialog', { name: 'Show in New Writeups' }))
    await answerDialog(editor.page, 'Show in New Writeups', 'Show')
    await expect(line.getByText('(h?)')).toBeVisible({ timeout: 10000 })
    await demo.show(line)
    await expect(hide, 'and so does the eye in the sidebar').toBeVisible({ timeout: 10000 })
    await demo.show(hide)

    await demo.step(member.page, 'reloads: it is back')
    await member.page.reload()
    await expect(row(member)).toBeVisible({ timeout: 10000 })
    await demo.show(row(member))
  }, { cleanup })
})
