const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const msg = require('./fixtures/messages')
const { loginAs } = require('./fixtures/auth')

/**
 * An editor cool reaches Page of Cool and the author.
 *
 * An editor opens a member's e2node and clicks Editor Cool. Page of Cool's Latest Cool Nodes
 * lists it, cooled by that editor, and the member gets Cool Man Eddie's message that the node
 * they wrote in was editor cooled. A second editor sees it cooled but can't uncool it, and is
 * told who cooled it.
 *
 * Users: throwaway e2e_tmp_* members made and removed by tools/e2e-member.pl (pw "blah"): the
 * author (with one writeup) and two Content Editors. Desktop reads the Messages nodelet; on a
 * phone (E2E_DEMO_DEVICE=mobile) the Inbox.
 */
test.setTimeout(demo.DEMO ? 200000 : 60000)

const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an editor cool reaches Page of Cool and the author', async ({ browser }) => {
  const editor = await demo.actor(browser, 'an editor', '#2f6f8f')
  const author = await demo.actor(browser, 'the author', '#38495e')
  const n = Date.now() % 1e5
  const names = { author: `e2e_tmp_ecau${n}`, editor: `e2e_tmp_eced${n}`, other: `e2e_tmp_ecot${n}` }
  let made

  const cleanup = async () => {
    if (made) {
      await demo.shell([editor, author], `${PERL} 'initEverything("everything"); ` +
        `my $l = $DB->getNode("coollink", "linktype"); $DB->sqlDelete("links", "from_node=${made.e2node} AND linktype=$l->{node_id}"); ` +
        `$DB->removeFromNodegroup($DB->getNode("coolnodes", "nodegroup"), ${made.e2node}, -1)'`,
        'takes the cool off')
    }
    await demo.shell([editor, author], `${MEMBER_TOOL} remove ${names.author} ${names.editor} ${names.other}`,
      'removes the test members and everything they made', { result: (o) => o.trim().replace(/\n/g, ', ') })
  }

  await demo.scenario('editor-cool', [editor, author], async () => {
    const out = await demo.shell([editor, author],
      `${MEMBER_TOOL} create ${names.author} --writeup && ` +
      `${MEMBER_TOOL} create ${names.editor} --usergroup "Content Editors" && ` +
      `${MEMBER_TOOL} create ${names.other} --usergroup "Content Editors"`,
      'makes an author with a writeup, and two editors', { result: (o) => o.trim().split('\n').length + ' members' })
    made = JSON.parse(out.trim().split('\n')[0])
    expect(made.e2node, 'the author has an e2node').toBeTruthy()

    await Promise.all([loginAs(editor.page, names.editor, 'blah'), loginAs(author.page, names.author, 'blah')])
    await msg.setNodelets(author.page, [msg.NODELETS.messages])
    await Promise.all([editor.page.goto('/'), author.page.goto('/')]) // warm workers, the way members arrive

    await demo.step(editor.page, "opens the member's e2node and clicks Editor Cool")
    await editor.page.goto(`/node/${made.e2node}`)
    const cool = editor.page.getByRole('button', { name: 'Editor Cool' })
    await expect(cool).toBeEnabled({ timeout: 10000 })
    const cooled = editor.page.waitForResponse((r) => r.url().endsWith(`/api/cool/edcool/${made.e2node}`), { timeout: 10000 })
    await demo.click(cool)
    expect((await (await cooled).json()).action, 'the node is cooled').toBe('cooled')
    const star = editor.page.getByRole('button', { name: 'Cooled' })
    await expect(star).toBeVisible()
    await demo.show(star)

    await demo.step(editor.page, 'opens Page of Cool')
    await editor.page.goto('/title/Page%20of%20Cool')
    const row = editor.page.locator('.page-of-cool__table tr', { has: editor.page.locator(`a[href="/node/${made.e2node}"]`) })
    await expect(row, 'the node is in Latest Cool Nodes').toHaveCount(1, { timeout: 10000 })
    await expect(row, 'cooled by the editor').toContainText(names.editor)
    await demo.show(row)

    await demo.step(author.page, 'reloads and reads their messages')
    await author.page.reload()
    const eddie = (await msg.messageTexts(author)).filter({ hasText: 'was editor cooled' })
    await expect(eddie, 'Cool Man Eddie tells the author').toHaveCount(1, { timeout: 10000 })
    await demo.show(eddie)

    // A second editor, in a context that isn't recorded
    await demo.note(editor, 'A second editor', 'signs in elsewhere and opens the e2node')
    const context = await browser.newContext()
    try {
      const page = await context.newPage()
      await loginAs(page, names.other, 'blah')
      await page.goto(`/node/${made.e2node}`)
      const theirs = page.getByRole('button', { name: 'Cooled' })
      await expect(theirs, 'they see it cooled').toBeVisible({ timeout: 10000 })
      await expect(theirs, "but can't uncool it").toBeDisabled()
      await expect(theirs, 'and are told who cooled it').toHaveAttribute('title', `Editor cooled by ${names.editor}`)
    } finally {
      await context.close()
    }
    await demo.note(editor, 'The second editor', `sees it cooled, can't uncool it, and is told "Editor cooled by ${names.editor}"`)
  }, { cleanup })
})
