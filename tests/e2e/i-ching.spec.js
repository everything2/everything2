const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')

/**
 * Everything I Ching casts a hexagram and the one it changes into, each over its own text.
 *
 * The dev site has none of the hexagrams' e2nodes, so the test writes all sixty-four up with one
 * throwaway writeup, and removes them again. A guest casts; nobody's account is touched.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -MEverything::API::everything_i_ching -e'
const START = 'initEverything "everything"; my @names = values %Everything::API::everything_i_ching::FIGURES; my $root = $DB->getNode("root", "user");'
const WRITE = `${START}
  my $w = $DB->insertNode("I Ching e2e (thing)", "writeup", $root, { doctext => "<p>The superior noder reads the <b>signs</b> and visits [Welcome to Everything].</p>" }, 1);
  for (@names) { my $id = $DB->insertNode($_, "e2node", $root, {}, 1); $DB->insertIntoNodegroup($id, -1, $w); }
  print scalar(@names), " hexagrams written up";`
const REMOVE = `${START}
  for (@names) { my $n = $DB->getNode($_, "e2node") or next; $DB->nukeNode($n, -1, 0, 1); }
  my $w = $DB->getNode("I Ching e2e (thing)", "writeup"); $DB->nukeNode($w, -1, 0, 1) if $w;`

test('a cast shows both hexagrams with their texts, and re-divine casts again', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 120000 : 60000)
  const guest = await demo.actor(browser, 'a guest', '#38495e')
  const { page } = guest

  await demo.scenario('i-ching', [guest], async () => {
    await page.goto('/')
    await demo.shell(guest, `${PERL} '${WRITE}'`, 'write the hexagrams up', { result: (out) => out.trim() })

    await demo.step(page, 'opens Everything I Ching')
    await page.goto('/title/Everything%20I%20Ching')
    const texts = page.locator('.e2-iching__text-td')
    await expect(texts).toHaveCount(2)
    for (const text of await texts.all()) {
      await expect(text).toHaveText('The superior noder reads the signs and visits Welcome to Everything.')
      await expect(text.locator('b')).toHaveText('signs')
      await expect(text.getByRole('link', { name: 'Welcome to Everything' })).toBeVisible()
    }
    await expect(page.locator('.e2-iching__hex-table')).toHaveCount(2)
    await demo.show(texts.first())

    await demo.step(page, 'casts again')
    const cast = page.waitForResponse('**/api/everything_i_ching')
    await demo.click(page.getByRole('link', { name: 're-divine' }))
    expect((await (await cast).json()).success).toBe(1)
    await expect(texts).toHaveCount(2)
    await demo.show(texts.last())
  }, { cleanup: async () => { await demo.shell(guest, `${PERL} '${REMOVE}'`, 'remove them') } })
})
