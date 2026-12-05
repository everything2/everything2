const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * A sheriff posts a bounty on Everything's Most Wanted and pays it out to the member who filled it.
 *
 * The sheriff posts a 10 GP bounty on a nodeshell; the other member sees it on the board. The
 * sheriff pays the GP reward to them: the bounty leaves the board, Justice Served records it, and
 * the winner's Epicenter says they gained 10 GP.
 *
 * Users (pw "test123"): e2e_editor is the sheriff (in the sheriffs usergroup, which lets a member
 * below level 3 post; 300 GP, so up to 30 GP a bounty). e2e_chanop is the winner. No other spec
 * posts bounties or changes either user's GP.
 * Watch: `./tools/e2e-demo.sh most-wanted-bounty`.
 */
const PAGE = '/title/Everything%27s%20Most%20Wanted'

test("a sheriff posts a bounty and pays it to the member who filled it", async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 240000 : 90000)
  const sheriff = await demo.actor(browser, 'e2e_editor (sheriff)', '#38495e')
  const winner = await demo.actor(browser, 'e2e_chanop (fills it)', '#2f6f8f')
  const word = `mw${Date.now().toString(36)}`
  const details = `Wanted: a writeup on tomatoes, ${word}`

  const cleanup = async () => {
    const state = await (await sheriff.page.request.get('/api/bounties')).json().catch(() => ({}))
    if (state.has_bounty) await sheriff.page.request.post('/api/bounties/remove', { data: {} }).catch(() => {})
  }

  await demo.scenario('most-wanted-bounty', [sheriff, winner], async () => {
    await demo.shell([sheriff, winner],
      `docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e '` +
      `initEverything("everything"); for (["e2e_editor", 300], ["e2e_chanop", 150]) { ` +
      `my $u = $DB->getNode($_->[0], "user"); $u->{GP} = $_->[1]; $DB->updateNode($u, -1); print "$u->{title}: $u->{GP} GP " }'`,
      'starts both users at their seeded GP (each run moves 10 GP between them)',
      { result: (out) => out.trim() })
    await Promise.all([loginAs(sheriff.page, 'e2e_editor', 'test123'), loginAs(winner.page, 'e2e_chanop', 'test123')])
    await Promise.all([sheriff.page.goto('/'), winner.page.goto('/')]) // warm workers, the way members arrive
    await cleanup() // a bounty left by an interrupted run

    await demo.step(sheriff.page, "opens Everything's Most Wanted and posts a 10 GP bounty on \"tomato\"")
    await sheriff.page.goto(PAGE)
    await demo.click(sheriff.page.getByRole('button', { name: 'Add a Bounty' }))
    const form = sheriff.page.locator('.emw__modal')
    await form.getByPlaceholder('Enter nodeshell title').fill('tomato')
    await form.locator('input[type="number"]').fill('10')
    await form.locator('textarea').fill(details)
    await demo.click(form.getByRole('button', { name: 'Post Bounty' }))
    await expect(sheriff.page.locator('.emw__message'), 'the bounty is posted').toContainText('Your bounty has been posted', { timeout: 10000 })
    const mine = sheriff.page.locator('.emw__current-bounty')
    await expect(mine, 'the page shows it as their bounty').toContainText('10 GP')
    await demo.show(mine)

    await demo.step(winner.page, "opens Everything's Most Wanted")
    await winner.page.goto(PAGE)
    const row = winner.page.locator('.emw__table tr', { hasText: word })
    await expect(row, 'the bounty is on the board').toContainText('e2e_editor', { timeout: 15000 })
    await expect(row).toContainText('tomato')
    await expect(row).toContainText('10')
    await demo.show(row)

    await demo.step(sheriff.page, 'pays the GP reward to e2e_chanop')
    await demo.click(sheriff.page.getByRole('button', { name: 'Pay out GP reward' }))
    const pay = sheriff.page.locator('.emw__modal')
    await pay.getByPlaceholder('Enter username').fill('e2e_chanop')
    await demo.click(pay.getByRole('button', { name: 'Pay 10 GP' }))
    await expect(sheriff.page.locator('.emw__message'), 'the reward is paid')
      .toContainText('rewarded the bounty of 10 GP', { timeout: 10000 })
    await demo.show(sheriff.page.locator('.emw__message'))

    await demo.step(winner.page, 'reloads the page')
    await winner.page.reload()
    await expect(winner.page.locator('.emw__table'), 'the bounty has left the board').not.toContainText(word, { timeout: 15000 })
    const justice = winner.page.locator('.emw__justice-list li').first()
    await expect(justice, 'Justice Served records it').toContainText('e2e_chanop')
    await expect(justice).toContainText('10 GP')
    await expect(justice).toContainText('e2e_editor')
    await demo.show(justice)
    const gained = winner.page.locator('#epicenter #gp')
    await expect(gained, 'and their Epicenter says they gained the GP').toContainText('You gained 10 GP', { timeout: 10000 })
    await demo.show(gained)
  }, { cleanup })
})
