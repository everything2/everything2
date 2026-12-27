const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * On a phone, the open chat asks for nothing while the browser shows another tab or app, and
 * catches up at once when the member is back. After a failed load, Retry starts it going again (#4587).
 *
 * normaluser20 opens the chat and switches away for five minutes; normaluser22 says something
 * meanwhile. Back in the tab, it's there. Then the connection drops for a while, and Retry brings
 * the chat back, with the next message arriving by itself.
 *
 * The clock is the test's own, so five minutes take a moment. A hidden tab is what the browser reports
 * (document.hidden); a test can't really cover one.
 *
 * Users: normaluser20 and normaluser22 (pw "blah"), outside. Their messages are removed after.
 * Watch it: `./tools/e2e-demo.sh chat-in-hidden-tab`
 */
test.setTimeout(demo.DEMO ? 180000 : 90000)

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('the chat on a phone rests in a hidden tab and catches up after', async ({ browser }) => {
  const reader = await demo.actor(browser, 'normaluser20 (reading)', '#38495e', { device: 'mobile' })
  const { page } = reader
  const otherCtx = await browser.newContext()
  const other = await otherCtx.newPage()
  const stamp = Date.now()
  const says = async (text) => {
    const sent = await other.request.post('/api/chatter/create', { data: { message: `${text} ${stamp}` } })
    expect((await sent.json()).success, 'the message was sent').toBeTruthy()
  }
  const wait = { timeout: 15000 }
  const line = (text) => page.locator('.mobile-chat-list').getByText(`${text} ${stamp}`)
  const showTab = (visible) => page.evaluate((shown) => {
    Object.defineProperty(document, 'hidden', { configurable: true, value: !shown })
    document.dispatchEvent(new Event('visibilitychange'))
  }, visible)
  let asked = 0
  let askedByDrawer = 0 // it wants 50 lines; the page's own Chatterbox has its own timer
  page.on('request', (r) => {
    if (!r.url().includes('/api/chatter/?')) return
    asked++
    if (r.url().includes('limit=50')) askedByDrawer++
  })

  const cleanup = async () => {
    await otherCtx.close()
    await demo.shell(reader, `${PERL} 'initEverything("everything"); $DB->sqlDelete("message", "msgtext LIKE \\"%${stamp}\\""); print "removed"'`,
      'removes the messages', { result: (o) => o.trim() })
  }

  await demo.scenario('chat-in-hidden-tab', [reader], async () => {
    await page.clock.install()
    await Promise.all([loginAs(page, 'normaluser20', 'blah'), loginAs(other, 'normaluser22', 'blah')])
    await demo.step(page, 'opens the chat, then goes to another tab for five minutes')
    await demo.click(page.getByRole('button', { name: /^(\d+\+?\s*)?Chat$/ }))
    await expect(page.locator('.mobile-chat-list')).toBeVisible(wait)
    await expect.poll(() => asked, wait).toBeGreaterThan(0)
    await showTab(false)
    asked = 0
    await page.clock.runFor(300000)
    expect(asked, 'nothing was asked for in the hidden tab').toBe(0)

    await demo.note(reader, 'normaluser22 says something meanwhile', '"back in five"')
    await says('back in five')
    await showTab(true)
    await demo.step(page, 'comes back: what was said is there at once')
    await expect(line('back in five')).toBeVisible(wait)
    await demo.show(line('back in five'))

    await demo.step(page, 'the connection drops')
    await page.route('**/api/chatter/?**', (route) => route.abort())
    await page.clock.runFor(31000)
    const failed = page.getByText('Error loading chat:')
    await expect(failed).toBeVisible(wait)
    await demo.show(failed)
    askedByDrawer = 0
    await page.clock.runFor(120000)
    expect(askedByDrawer, 'it does not keep trying by itself').toBe(0)

    await page.unroute('**/api/chatter/?**')
    await demo.step(page, 'Retry brings it back')
    await demo.click(page.getByRole('button', { name: 'Retry' }))
    await expect(line('back in five')).toBeVisible(wait)
    await says('did I miss anything?')
    await page.clock.runFor(31000)
    await demo.step(page, 'and the next message arrives by itself')
    await expect(line('did I miss anything?')).toBeVisible(wait)
    await demo.show(line('did I miss anything?'))
  }, { cleanup })
})
