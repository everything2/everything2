const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A member spends their last 5 GP on the Wheel of Surprise and still sees what they won (#4862).
 *
 * The prizes are the real, random ones. About 6 spins in 10 leave them with under 5 GP; when one
 * doesn't (they won GP), the harness puts them back to 5 GP and they spin again. After the spin that
 * leaves them short, the page shows the prize, says they don't have enough GP, and has no Spin button.
 *
 * User: normaluser9 (pw "blah"); no other spec uses them. The harness puts their GP and prizes back.
 * Watch: `./tools/e2e-demo.sh wheel-last-spin`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const USER = 'normaluser9'
const MAX_SPINS = 15

test('a member sees the prize from the spin that uses up their GP', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 300000 : 120000)
  const member = await demo.actor(browser, `${USER} (a member)`, '#38495e')
  const { page } = member
  let startingGP

  const setGP = (gp, why) => demo.shell(member,
    `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); my $was = $u->{GP}; ` +
    `$u->{GP} = ${gp}; $DB->updateNode($u, -1); print "was $was GP, now ${gp} GP"'`,
    why, { result: (o) => o.trim() })

  const cleanup = async () => {
    if (startingGP === undefined) return
    await demo.shell(member,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${USER}", "user"); ` +
      `$u->{GP} = ${startingGP}; $DB->updateNode($u, -1); my $v = Everything::Settings->of($u); ` +
      `delete @$v{qw(spin_wheel easter_eggs easter_eggs_bought tokens tokens_bought)}; Everything::Settings->save($u, $v); print "restored"'`,
      `puts ${USER}'s GP and prizes back`, { result: (o) => o.trim() })
  }

  await demo.scenario('wheel-last-spin', [member], async () => {
    await loginAs(page, USER, 'blah')
    await page.goto('/') // warm worker, the way members arrive

    const spin = page.getByRole('button', { name: 'Spin', exact: true })
    const prize = page.locator('.wheel-of-surprise__result')
    const wheel = page.locator('.wheel-of-surprise')

    for (let n = 1, left = 5; left >= 5; n++) {
      expect(n, 'a spin leaves them short before long').toBeLessThanOrEqual(MAX_SPINS)
      const out = await setGP(5, `leaves ${USER} with exactly 5 GP: one spin`)
      startingGP ??= Number(/was (-?\d+) GP/.exec(out)[1])
      await page.goto('/title/Wheel%20of%20Surprise')
      await demo.step(page, 'spins the wheel with their 5 GP')
      const answered = page.waitForResponse((r) => r.url().includes('/api/wheel/spin'), { timeout: 15000 })
      await demo.click(spin)
      left = (await (await answered).json()).user.GP
    }

    await expect(prize, 'the prize is on screen').toBeVisible({ timeout: 2000 })
    await expect(prize).not.toBeEmpty()
    await expect(wheel, 'with the reason they cannot spin again').toContainText("you don't have enough GP to spin the wheel")
    await expect(spin, 'and no Spin button').toHaveCount(0)
    await demo.show(prize)
  }, { cleanup })
})
