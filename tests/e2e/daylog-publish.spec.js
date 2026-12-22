const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Publishing a daylog, and the rules around it.
 *
 * A member publishes a draft titled with a date: the form already has it as a "log", kept out of
 * New Writeups. A second draft for the same day is refused in words, since they have a writeup
 * there. Then they empty the daylog: the page asks first, and it moves back to their drafts with
 * the text it had.
 *
 * User: a throwaway e2e_tmp_* member (tools/e2e-member.pl, pw "blah"), removed with all they wrote.
 * The day is in a far-off year, so it's never a real daylog.
 * Watch: `./tools/e2e-demo.sh daylog-publish` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e`

test('a daylog is published as a log, once a day, and goes back to drafts when emptied', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 60000)
  const member = await demo.actor(browser, 'a member', '#2f6f8f')
  const { page } = member
  const n = Date.now() % 1e6
  const name = `e2e_tmp_day${n}`
  const day = `December 22, ${3000 + n}`
  const text = 'Quiet day. Wrote this, had some tea, and went for a walk.'

  const cleanup = async () => {
    await demo.shell(member, `${MEMBER_TOOL} remove ${name}`,
      'removes the test member and everything they wrote', { result: (o) => o.trim() })
    // The e2node belongs to nobody, so it goes separately
    await demo.shell(member, `${PERL} 'initEverything("everything"); my $e = $DB->getNode("${day}", "e2node") or exit; $DB->nukeNode($e, -1, 1, 1); print "removed"'`,
      'removes the day', { result: (o) => o.trim() })
  }
  const draft = async (doctext) => {
    const r = await (await page.request.post('/api/drafts', { data: { title: day, doctext } })).json()
    expect(r.draft && r.draft.node_id, 'a draft').toBeTruthy()
    return r.draft.node_id
  }
  const openPublish = async (id) => {
    await page.goto(`/node/${id}`)
    await demo.click(page.getByTitle('Publish this draft'))
    await expect(page.locator('.publish-modal-select option:checked')).toHaveText('log', { timeout: 10000 })
  }

  await demo.scenario('daylog-publish', [member], async () => {
    await demo.shell(member, `${MEMBER_TOOL} create ${name}`, 'makes a member', { result: () => name })
    await loginAs(page, name, 'blah')
    await page.goto('/') // a warm worker, the way members arrive

    // 1. The form knows a daylog when it sees one
    const first = await draft(`<p>${text}</p>`)
    await demo.step(page, `opens their draft "${day}" and clicks Publish`)
    await openPublish(first)
    await demo.show(page.locator('.publish-modal-select'))
    const hide = page.locator('.publish-modal-checkbox')
    await expect(hide, 'kept out of New Writeups').toBeChecked()
    await demo.show(page.locator('.publish-modal-checkbox-label'))
    await demo.click(page.locator('.publish-modal-submit-btn'))
    await page.waitForURL((url) => url.pathname.startsWith('/title/'), { timeout: 15000 })
    const writeup = page.locator(`article#writeup_${first}`)
    await expect(writeup, 'it is published').toBeVisible({ timeout: 15000 })
    await expect(writeup, 'as a log').toContainText('log')
    await demo.show(writeup)

    // 2. One writeup each
    const second = await draft('<p>And another thing about today.</p>')
    await demo.step(page, 'tries to publish a second draft for the same day')
    await openPublish(second)
    await demo.click(page.locator('.publish-modal-submit-btn'))
    const refusal = page.getByText(`You already have a writeup in "${day}"`)
    await expect(refusal, 'refused, in words').toBeVisible({ timeout: 10000 })
    await demo.show(refusal)

    // 3. Emptying it asks first, then moves it to drafts
    await demo.step(page, 'edits the daylog and deletes all of its text')
    await page.goto(`/node/${first}`)
    await demo.click(page.getByTitle('Edit your writeup'))
    const editor = page.locator('.inline-editor .ProseMirror')
    await expect(editor).toContainText(text, { timeout: 15000 })
    await editor.click()
    await page.keyboard.press('Control+A')
    await page.keyboard.press('Delete')
    await demo.click(page.getByRole('button', { name: 'Update' }))
    const dialog = page.getByRole('dialog', { name: 'Move this writeup to drafts?' })
    await expect(dialog, 'the page asks').toBeVisible({ timeout: 10000 })
    await demo.show(dialog)
    await demo.step(page, 'clicks "Move to drafts"')
    await demo.click(dialog.getByRole('button', { name: 'Move to drafts' }))
    const kept = page.locator('.draft-page').getByText(text)
    await expect(kept, 'it is a draft again, with the text it had').toBeVisible({ timeout: 15000 })
    await demo.show(kept)

    await demo.step(page, 'the daylog no longer lists it')
    await page.goto(`/title/${encodeURIComponent(day)}`)
    await expect(page.locator('h1').first()).toContainText(day, { timeout: 10000 })
    await expect(page.locator(`article#writeup_${first}`)).toHaveCount(0)
    await demo.show(page.locator('h1').first())
  }, { cleanup })
})
