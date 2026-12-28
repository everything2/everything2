const { test, expect } = require('@playwright/test')
const demo = require('./fixtures/demo')
const { loginAs } = require('./fixtures/auth')

/**
 * Who can create and add to categories: Level 2, or an editor (#4872).
 *
 * A new member (normaluser11, Level 0) opens an e2node: there's no Add to Category button.
 * Display Categories says they can't contribute to the public "Coffee Culture" category, and
 * Create Category shows a note instead of the form.
 * Then a Level 2 member (made by the harness for this run) sees "Yes!" on Display Categories,
 * gets the Create Category form, opens the same e2node, and adds it to Coffee Culture with the
 * Add to Category button.
 *
 * normaluser11 (pw "blah") only views pages. The Level 2 member is created for this run and
 * deleted after, with the category link it added.
 */
test.setTimeout(demo.DEMO ? 180000 : 60000)

const NEWBIE = 'normaluser11'
const CATEGORY = 'Coffee Culture'
const TARGET = 'Perfect sourdough bread technique'
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/everything/t/lib -I/var/libraries/lib/perl5 -MEverything -e'

test('only Level 2 members and editors create and add to categories', async ({ browser }) => {
  const visitor = await demo.actor(browser, `${NEWBIE}, then a Level 2 member`, '#38495e')
  const { page } = visitor
  const member = `e2ecat-${Date.now().toString(36)}`
  const categoryRow = () => page.locator('tr', { has: page.getByRole('link', { name: CATEGORY, exact: true }) })

  const cleanup = async () => {
    await demo.shell(visitor,
      `${PERL} 'initEverything("everything"); my $u = $DB->getNode("${member}", "user"); exit 0 unless $u; ` +
      `my $c = $DB->getNode("${CATEGORY}", "category"); my $t = $DB->getNode("${TARGET}", "e2node"); my $lt = $DB->getNode("category", "linktype"); ` +
      `$DB->sqlDelete("links", "from_node=$c->{node_id} AND to_node=$t->{node_id} AND linktype=$lt->{node_id}"); ` +
      `$DB->nukeNode($u, -1, 0, 1); $DB->sqlDelete("user", "user_id=$u->{node_id}"); print "removed the member and the link"'`,
      'deletes the Level 2 member and takes the e2node back out of the category', { result: (o) => o.trim() || 'nothing to remove' })
  }

  await demo.scenario('category-add-rules', [visitor], async () => {
    // ---- A new member ----
    await demo.step(page, `${NEWBIE} (Level 0) opens an e2node`)
    await loginAs(page, NEWBIE, 'blah')
    await page.goto(`/title/${encodeURIComponent(TARGET)}`)
    await expect(page.locator('.page-actions, #mainbody').first()).toBeVisible({ timeout: 10000 })
    await expect(page.getByTitle('Add to category'), 'no Add to Category button below Level 2').toHaveCount(0)

    await demo.step(page, 'opens Display Categories')
    await page.goto('/title/Display%20Categories')
    await expect(categoryRow()).toContainText('No', { timeout: 10000 })
    await demo.show(categoryRow())

    await demo.step(page, 'opens Create Category')
    await page.goto('/title/Create%20Category')
    const note = page.locator('.create-category__warning-box')
    await expect(note).toHaveText('You can create and add to categories once you reach Level 2.', { timeout: 10000 })
    await expect(page.locator('.create-category form'), 'no form below Level 2').toHaveCount(0)
    await demo.show(note)

    // ---- A Level 2 member ----
    const made = await demo.shell(visitor,
      `${PERL} 'use TestSeed; initEverything("everything"); ` +
      `my $u = TestSeed::make_user($DB, $APP, title => "${member}", password => "blah", experience => 50000, numwriteups => 100); ` +
      `print "${member} is Level ", $APP->get_blessed_node($DB->getNodeById($u->{node_id}, "force"))->level'`,
      'creates a Level 2+ member for this run', { result: (o) => o.trim() })
    expect(made).toMatch(/Level ([2-9]|\d\d)/)

    await demo.step(page, 'signs in as a Level 2 member')
    await page.context().clearCookies()
    await page.goto('/')
    await loginAs(page, member, 'blah')

    await page.goto('/title/Display%20Categories')
    await expect(categoryRow()).toContainText('Yes!', { timeout: 10000 })
    await demo.show(categoryRow())

    await demo.step(page, 'opens Create Category')
    await page.goto('/title/Create%20Category')
    const form = page.locator('.create-category form')
    await expect(form).toBeVisible({ timeout: 10000 })
    await expect(page.locator('.create-category__warning-box')).toHaveCount(0)
    await demo.show(form.locator('.create-category__form-group').first())

    await demo.step(page, `adds "${TARGET}" to ${CATEGORY}`)
    await page.goto(`/title/${encodeURIComponent(TARGET)}`)
    await demo.click(page.getByTitle('Add to category'))
    const modal = page.locator('.modal-compact')
    const select = modal.locator('.modal-compact__select')
    await expect(select.locator('option', { hasText: CATEGORY })).toHaveCount(1, { timeout: 10000 })
    await select.selectOption({ label: await select.locator('option', { hasText: CATEGORY }).first().innerText() })
    await demo.click(modal.locator('.modal-compact__btn'))
    const status = modal.locator('.modal-compact__status')
    await expect(status).toHaveText(`Added to ${CATEGORY}`, { timeout: 10000 })
    await demo.show(status)
  }, { cleanup })
})
