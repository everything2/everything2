const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Homenode Inspector is an editors' page, and works for them (#4667).
 *
 * An editor who isn't an admin opens it, narrows the list to homenodes with outside links, finds an
 * account advertising on its homenode, and opens it. The page has no "Smite Spammer" for them, since
 * The Old Hooked Pole is for admins. A member who asks for the list is turned away.
 *
 * Users: e2e_editor and e2e_user (pw "test123"), who only look; a throwaway e2e_tmp_* member with
 * an advert on their homenode, removed after.
 * Watch: `./tools/e2e-demo.sh homenode-inspector` (E2E_DEMO_DEVICE=mobile too).
 */
const MEMBER_TOOL = 'docker exec e2devapp perl /var/everything/tools/e2e-member.pl'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an editor finds a spammer with Homenode Inspector', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 180000 : 90000)
  const editor = await demo.actor(browser, 'e2e_editor (an editor)', '#2f6f8f')
  const { page } = editor
  const name = `e2e_tmp_adv${Date.now() % 1e6}`

  const cleanup = () => demo.shell(editor, `${MEMBER_TOOL} remove ${name}`,
    'removes the advertising account', { result: (o) => o.trim() })

  await demo.scenario('homenode-inspector', [editor], async () => {
    await demo.shell(editor,
      `${MEMBER_TOOL} create ${name} && ${PERL} 'initEverything("everything"); my $u = $DB->getNode("${name}", "user"); ` +
      `$u->{doctext} = "Best prices! [http://shop.example.com|Buy now]"; $DB->updateNode($u, -1); $DB->sqlUpdate("user", { -lasttime => "NOW() - INTERVAL 1 HOUR" }, "user_id=$u->{node_id}"); print "saved"'`,
      'makes an account with an advert on its homenode', { result: () => name })

    await loginAs(page, 'e2e_editor', 'test123')
    await page.goto('/') // a warm worker, the way editors arrive
    await demo.step(page, 'opens Homenode Inspector')
    await page.goto('/title/Homenode%20Inspector')
    const only = page.getByLabel('Only homenodes with external links')
    await expect(only, 'the page is theirs to use').toBeVisible({ timeout: 10000 })
    await expect(page.getByText(/Found \d+ matching homenodes/)).toBeVisible({ timeout: 10000 })
    await demo.show(page.locator('.homenode-inspector__options'))

    await demo.step(page, 'asks for homenodes with outside links')
    await demo.click(only)
    await demo.click(page.getByRole('button', { name: 'Go', exact: true }))
    await page.waitForURL(/extlinks=1/, { timeout: 10000 })
    const found = page.locator('.homenode-inspector__result-item', { hasText: name })
    await expect(found, 'the advert is listed').toContainText('Buy now', { timeout: 10000 })
    await demo.show(found)

    await expect(page.getByRole('link', { name: 'Smite Spammer' }), "no link to an admins' page").toHaveCount(0)

    await demo.step(page, 'opens the account')
    await demo.click(found.getByRole('link', { name }))
    await expect(page.locator('h1').first()).toContainText(name, { timeout: 10000 })
    await demo.show(page.locator('h1').first())

    // The other side of the rule
    const other = await browser.newContext()
    const theirs = await other.newPage()
    await loginAs(theirs, 'e2e_user', 'test123')
    const answer = await (await theirs.request.get('/api/homenode_inspector')).json()
    expect(answer.success, 'a member is turned away').toBe(0)
    await other.close()
  }, { cleanup })
})
