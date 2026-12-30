const { test, expect } = require('@playwright/test')
const { loginAsE2EEditor, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An editor turns on node note notifications from Settings and gets one.
 *
 * e2e_admin starts without the Notifications nodelet. In Settings they choose "nodenote" on the
 * Notifications tab, add the nodelet with the button there, and save; the nodelet is then in their
 * sidebar. e2e_editor adds a note to a document, and e2e_admin's nodelet says so and links to the
 * document. They dismiss it, and it stays gone. Last, they take the nodelet out again in Settings,
 * and the sidebar follows.
 *
 * Users: e2e_admin, whose notification choices and sidebar no other spec changes, and e2e_editor.
 * e2e_admin makes the document and deletes it. The harness puts their settings back.
 *
 * Desktop only. Watch: `./tools/e2e-demo.sh notifications-nodelet`
 */
const READER = 'e2e_admin'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an editor asks for node note notifications and gets one', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const reader = await demo.actor(browser, `${READER} (wants to know)`, '#38495e')
  const noter = await demo.actor(browser, 'e2e_editor (writes the note)', '#2f6f8f')
  const title = `Notified note ${Date.now().toString(36)}`
  const nodelet = reader.page.locator('#notifications')
  const entry = nodelet.locator('#notifications_list li', { hasText: title })
  const settings = reader.page.locator('#mainbody')
  let docId
  let before

  const perl = (code, what) => demo.shell(reader,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${READER}", "user", "force"); my $v = Everything::Settings->of($u); ${code}'`,
    what, { result: () => 'done' })
  const save = async () => {
    await demo.click(reader.page.getByRole('button', { name: 'Save Changes' }).first())
    await expect(reader.page.getByRole('button', { name: 'Save Changes' }).first(), 'the changes are saved').toBeDisabled({ timeout: 10000 })
  }
  const openSettings = async (tab) => {
    await reader.page.goto(`/title/Settings#${tab}`)
    await expect(reader.page.getByRole('button', { name: 'Save Changes' }).first()).toBeVisible({ timeout: 10000 })
  }

  const cleanup = async () => {
    if (before) {
      await perl(`my ($n, $s) = map { pack "H*", $_ } split /:/, "${before}", -1; ` +
        `length $n ? ($v->{nodelets} = $n) : delete $v->{nodelets}; length $s ? ($v->{settings} = $s) : delete $v->{settings}; ` +
        `Everything::Settings->save($u, $v); print "put back"`, 'puts the sidebar and notification choices back')
    }
    if (docId) await reader.page.request.post(`/api/nodes/${docId}/action/delete`).catch(() => {})
  }

  await demo.scenario('notifications-nodelet', [reader, noter], async () => {
    await Promise.all([loginAsE2EAdmin(reader.page), loginAsE2EEditor(noter.page)])
    const doc = await (await reader.page.request.post('/api/node/create', { data: { type: 'document', title } })).json()
    docId = doc.node_id
    expect(docId).toBeTruthy()

    const out = await perl('print "had=", unpack("H*", $v->{nodelets} // ""), ":", unpack("H*", $v->{settings} // ""), "\\n"; ' +
      'my $id = $DB->getNode("Notifications", "nodelet")->{node_id}; my $list = $v->{nodelets} || join(",", @{$Everything::CONF->default_nodelets}); ' +
      '$v->{nodelets} = join(",", grep { $_ != $id } split /,/, $list); delete $v->{settings}; Everything::Settings->save($u, $v)',
      `takes Notifications out of ${READER}'s sidebar`)
    before = out.match(/had=(\S*)/)[1]

    // 1. Turn it on
    await reader.page.goto('/')
    await expect(nodelet).toHaveCount(0)
    await demo.step(reader.page, 'opens Settings: Notifications')
    await openSettings('notifications')
    const choice = settings.locator('.settings-notification-label', { hasText: 'nodenote' })
    await demo.step(reader.page, 'asks to hear about node notes')
    await demo.click(choice)
    await expect(choice.locator('input')).toBeChecked()
    await demo.click(reader.page.getByRole('button', { name: 'Add Notifications Nodelet' }))
    await save()

    await demo.step(reader.page, 'the nodelet is in the sidebar')
    await reader.page.goto('/')
    await expect(nodelet).toBeVisible({ timeout: 10000 })
    await expect(entry).toHaveCount(0)
    await demo.show(nodelet)

    // 2. Somebody writes a note
    await noter.page.goto(`/node/${docId}`)
    await demo.step(noter.page, 'adds a note to a document')
    const note = await noter.page.request.post(`/api/nodenotes/${docId}/create`, { data: { notetext: 'needs a second look' } })
    expect(note.status()).toBe(200)

    await demo.step(reader.page, 'opens a page: there it is')
    await reader.page.goto('/')
    await expect(entry).toHaveCount(1, { timeout: 10000 })
    await expect(entry).toContainText('Node note added to')
    await demo.show(entry)

    await demo.step(reader.page, 'and it leads to the document')
    await demo.click(entry.getByRole('link', { name: title }))
    await expect(reader.page.getByRole('heading', { name: title }).first()).toBeVisible({ timeout: 10000 })

    await demo.step(reader.page, 'dismisses it')
    await demo.click(entry.locator('.dismiss'))
    await expect(entry).toHaveCount(0, { timeout: 10000 })
    await reader.page.goto('/')
    await expect(nodelet).toBeVisible({ timeout: 10000 })
    await expect(entry, 'and it stays gone').toHaveCount(0)

    // 3. Take the nodelet out again
    await demo.step(reader.page, 'takes the nodelet out in Settings')
    await openSettings('nodelets')
    await demo.click(settings.locator('.settings-nodelet-item', { hasText: 'Notifications' }).getByTitle('Remove nodelet'))
    await save()
    await reader.page.goto('/')
    await expect(reader.page.locator('#epicenter')).toBeVisible({ timeout: 10000 })
    await expect(nodelet).toHaveCount(0)
  }, { cleanup })
})
