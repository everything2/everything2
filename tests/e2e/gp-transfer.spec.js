const { test, expect } = require('@playwright/test')
const { loginAs, loginAsE2EAdmin } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * An admin gives a member GP, and the member hears about it and spends it.
 *
 * e2e_admin superblesses a member with 5 GP. The member's Epicenter says they gained 5 GP. They
 * spin the Wheel of Surprise, which takes 5 GP.
 *
 * Users: e2e_admin and normaluser27 (pw "blah"); no other spec changes normaluser27's GP. The
 * harness starts the member at 0 GP and puts everything back after. Desktop only: phones have no
 * Epicenter. Watch: `./tools/e2e-demo.sh gp-transfer`
 */
test.setTimeout(demo.DEMO ? 180000 : 120000)

const MEMBER = 'normaluser27'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'

test('an admin gives GP, and the member is told and can spend it', async ({ browser }) => {
  const admin = await demo.actor(browser, 'e2e_admin (gives GP)', '#38495e')
  const member = await demo.actor(browser, `${MEMBER} (gets it)`, '#2f6f8f')
  const gained = member.page.locator('#epicenter #gp')
  let before

  const perl = (code, what) => demo.shell(member,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${MEMBER}", "user", "force"); my $v = Everything::Settings->of($u); ${code}'`,
    what, { result: (o) => o.replace(/had=\S+ /, '').trim() })

  const cleanup = async () => {
    if (!before) return
    // What a spin can win goes back too
    await perl(`@$u{qw(GP karma experience)} = (${before.balances.join(', ')}); $DB->updateNode($u, -1); $v = Everything::Settings->of($u); ` +
      `my %was = map { pack "H*", $_ } split /[.]/, "${before.vars}", -1; %$v = %was; Everything::Settings->save($u, $v); print "put back"`,
    `puts ${MEMBER}'s balances back`)
  }

  await demo.scenario('gp-transfer', [admin, member], async () => {
    await Promise.all([loginAsE2EAdmin(admin.page), loginAs(member.page, MEMBER, 'blah')])
    const out = await perl('print "had=", join(":", map { int($u->{$_} || 0) } qw(GP karma experience)), "/", join(".", map { unpack "H*", $_ // "" } %$v), " "; ' +
      '$u->{GP} = 0; $DB->updateNode($u, -1); delete $v->{GPoptout}; Everything::Settings->save($u, $v); print "0 GP"', `starts ${MEMBER} at 0 GP`)
    const [, balances, vars] = out.match(/had=([^/]+)\/(\S*)/)
    before = { balances: balances.split(':'), vars }
    await member.page.goto('/title/Settings') // the site now remembers 0 GP
    await expect(gained).toHaveCount(0)

    await demo.step(admin.page, 'opens Superbless')
    await admin.page.goto('/title/Superbless')
    await admin.page.getByPlaceholder('Enter username').first().fill(MEMBER, { timeout: 10000 })
    await admin.page.locator('.admin-bestow__input--amount').first().fill('5')
    await demo.step(admin.page, `gives ${MEMBER} 5 GP`)
    await demo.click(admin.page.getByRole('button', { name: 'Superbless', exact: true }))
    const result = admin.page.locator('.admin-bestow__results')
    await expect(result).toContainText(`${MEMBER} was given 5 GP`, { timeout: 10000 })
    await demo.show(result)

    await demo.step(member.page, 'opens the Wheel of Surprise')
    await member.page.goto('/title/Wheel+of+Surprise')
    await expect(gained, 'the Epicenter says so').toHaveText('Yay! You gained 5 GP!', { timeout: 10000 })
    await demo.show(gained)
    const wheel = member.page.locator('.wheel-of-surprise')
    await expect(wheel.locator('.wheel-of-surprise__gp-info')).toContainText('Current GP: 5')

    await demo.step(member.page, 'spins it for 5 GP')
    const spun = member.page.waitForResponse((r) => r.url().includes('/api/wheel/') && r.request().method() === 'POST', { timeout: 10000 })
    await demo.click(wheel.getByRole('button', { name: /Spin/ }))
    expect((await (await spun).json()).success).toBeTruthy()
    await expect(wheel.locator('.wheel-of-surprise__result')).toBeVisible({ timeout: 10000 })
    await demo.show(wheel.locator('.wheel-of-surprise__result'))
  }, { cleanup })
})
