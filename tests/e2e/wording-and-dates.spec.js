const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs, loginAsRoot } = require('./fixtures/auth')

/**
 * Wording, dates and search engines (#4875):
 *   - a guest (as a crawler sees it): Message Inbox and a missing node are noindex; a public page isn't;
 *   - a member with no votes left: a writeup's vote buttons are greyed out and say why;
 *     the writeup's date and Everything New Nodes use the shared date style; Sign Up says they're
 *     already signed in instead of showing the form;
 *   - root: Who Killed What fills in the name being shown.
 *
 * The harness makes the member (0 votes left) and deletes them after; root only views pages.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/everything/t/lib -I/var/libraries/lib/perl5 -MEverything -e'
const WRITEUP = '/title/Quick%20brown%20fox'
const SHORT_DATE = /^[A-Z][a-z]{2} \d{1,2}, \d{4}$/
const DATE_TIME = /^[A-Z][a-z]{2} \d{1,2}, \d{4}, \d{2}:\d{2} [AP]M$/

test('wording, dates and robots tags', async ({ browser }) => {
  const visitor = await demo.actor(browser, 'a guest, a member with no votes left, then root', '#38495e')
  const { page } = visitor
  const member = `e2ewords-${Date.now().toString(36)}`
  const robots = () => page.locator('meta[name="robots"]').getAttribute('content')

  const cleanup = async () => {
    await demo.shell(visitor,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${member}", "user") or exit 0; ` +
      `$DB->nukeNode($u, -1, 0, 1); $DB->sqlDelete("user", "user_id=$u->{node_id}"); print "removed ${member}"'`,
      'deletes the member', { result: (o) => o.trim() || 'nothing to remove' })
  }

  await demo.scenario('wording-and-dates', [visitor], async () => {
    // ---- a guest, as a search engine sees the site ----
    await demo.step(page, 'a guest opens Message Inbox')
    await page.goto('/title/Message%20Inbox')
    expect(await robots()).toBe('noindex,follow')
    await demo.note(visitor, 'robots tag on Message Inbox', 'noindex,follow')

    await demo.step(page, 'opens a node that does not exist')
    await page.goto(`/title/No such node ${Date.now()}`)
    expect(await robots()).toBe('noindex,follow')
    await demo.note(visitor, 'robots tag on a missing node', 'noindex,follow')

    await page.goto('/title/Display%20Categories')
    expect(await robots()).toBe('index,follow')
    await demo.note(visitor, 'robots tag on Display Categories (public)', 'index,follow')

    // ---- a member with no votes left ----
    await demo.shell(visitor,
      `${PERL} 'use TestSeed; initEverything("everything"); ` +
      `TestSeed::make_user($DB, $APP, title => "${member}", password => "blah", votesleft => 0); print "${member}, 0 votes left"'`,
      'makes a member with no votes left today', { result: (o) => o.trim() })

    await demo.step(page, 'signs in as a member with no votes left and opens a writeup')
    await loginAs(page, member, 'blah')
    await page.goto(WRITEUP)
    const votes = page.locator('.wu_vote button').first().locator('..')
    const buttons = page.locator('.wu_vote button')
    await expect(buttons).toHaveCount(2, { timeout: 10000 })
    for (const b of await buttons.all()) {
      await expect(b).toBeDisabled()
      await expect(b).toHaveAttribute('title', 'You have no votes left today')
    }
    await demo.show(votes)
    const date = page.locator('.wu_dtcreate .date').first()
    await expect(date).toHaveText(SHORT_DATE)
    await expect(date).toHaveAttribute('title', DATE_TIME)
    await demo.show(date)

    await demo.step(page, 'opens Everything New Nodes')
    await page.goto('/title/Everything%20New%20Nodes')
    const firstDate = page.locator('.nodelist__date').first()
    await expect(firstDate).toHaveText(DATE_TIME, { timeout: 10000 })
    await demo.show(firstDate)

    await demo.step(page, 'opens Sign Up')
    await page.goto('/title/Sign%20Up')
    const signedIn = page.locator('.signup__signed-in')
    await expect(signedIn).toHaveText(`You're already signed in as ${member}. To make another account, sign out first.`, { timeout: 10000 })
    await expect(page.locator('.signup form')).toHaveCount(0)
    await demo.show(signedIn)

    // ---- root ----
    await demo.step(page, 'signs in as root and opens Who Killed What')
    await page.context().clearCookies()
    await page.goto('/')
    await loginAsRoot(page)
    await page.goto('/title/Who%20Killed%20What')
    const box = page.locator('input[name="heavenuser"]')
    await expect(box).toHaveValue('root', { timeout: 10000 })
    await demo.show(page.locator('.who-killed__form'))
  }, { cleanup })
})
