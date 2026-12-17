const { test, expect } = require('@playwright/test')
const { loginAsRoot } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Each page shows its title once (#4743). The page header holds the page's only <h1>
 * (`h1.page-header__title`); the page itself doesn't repeat the title as another heading.
 *
 * Read-only: root (an admin, so every page below is visible) only views pages. Every page is
 * checked; a recording (`./tools/e2e-demo.sh page-title-headings`) stops on a few of them.
 */
const SHOWN = new Set(['Costume Remover', 'Debate', 'Everything Poll Creator', 'Settings', 'Blind Voting Booth', 'Usergroup Picks'])
const PAGES = [
  ['Costume Remover', '/title/Costume%20Remover'],
  ['Database table', '/node/dbtable/document'],
  ['Datastash', '/node/datastash/newwriteups'],
  ['Edit weblog menu', '/title/Edit%20weblog%20menu'],
  ['Node backup', '/title/Node%20backup'],
  ['Everything Quote Server', '/title/Everything%20Quote%20Server'],
  ['E2 client', '/node/e2client/Test%20E2%20Client'],
  ['Debate', '/node/debate/Seed%20Debate%20for%20PageState'],
  ['Debate, editing', '/node/debate/Seed%20Debate%20for%20PageState?displaytype=edit'],
  ['Debate, replying', '/node/debate/Seed%20Debate%20for%20PageState?displaytype=replyto'],
  ['Collaboration', '/node/collaboration/Seed%20Collaboration%20for%20PageState'],
  ['Everything Poll Archive', '/title/Everything%20Poll%20Archive'],
  ['Everything User Search', '/title/Everything%20User%20Search'],
  ["Dr. Nate's Secret Lab", "/title/Dr.%20Nate's%20Secret%20Lab"],
  ['E2 Gift Shop', '/title/E2%20Gift%20Shop'],
  ['Quick Rename', '/title/Quick%20Rename'],
  ['Everything Poll Creator', '/title/Everything%20Poll%20Creator'],
  ['New user images', '/title/New%20user%20images'],
  ['Everything Poll Directory', '/title/Everything%20Poll%20Directory'],
  ['Sanctify user', '/title/Sanctify%20user'],
  ['SQL Prompt', '/title/SQL%20Prompt'],
  ['User vars', '/user/root?displaytype=editvars'],
  ['Profile edit', '/user/root?displaytype=edit'],
  ['Recalculate XP', '/title/Recalculate%20XP'],
  ['Recalculated Users', '/title/Recalculated%20Users'],
  ['Voting/Experience System', '/title/The%20Everything2%20Voting%2FExperience%20System'],
  ['Settings', '/title/Settings'],
  ['Topic Archive', '/title/Topic%20Archive'],
  ["Wharfinger's Linebreaker", "/title/Wharfinger's%20Linebreaker"],
  ['What does what', '/title/What%20does%20what'],
  ['Usergroup Picks', '/title/Usergroup%20Picks'],
  ['News Archives', '/title/News%20Archives'],
  // These repeated the title as an <h2>/<h3>
  ['Recent Node Notes', '/title/Recent%20Node%20Notes'],
  ['Manna from Heaven', '/title/Manna%20from%20Heaven'],
  ['Show User Vars', '/title/Show%20User%20Vars'],
  ['Altar of Sacrifice', '/title/Altar%20of%20Sacrifice'],
  ["Everything's Obscure Writeups", "/title/Everything's%20Obscure%20Writeups"],
  ['Blind Voting Booth', '/title/Blind%20Voting%20Booth'],
  ['Macro FAQ', '/title/Macro%20FAQ'],
  ['Server Telemetry', '/title/Server%20Telemetry'],
  ['Admin Settings', '/title/Admin%20Settings'],
  ['Your Gravatar', '/title/Your%20Gravatar'],
  ['Edev Documentation Index', '/title/Edev%20Documentation%20Index'],
  ['Notelet Editor', '/title/Notelet%20Editor'],
]

const norm = (s) => s.replace(/\s+/g, ' ').trim().toLowerCase()

test('each page shows its title once', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 600000 : 180000)
  const admin = await demo.actor(browser, 'root', '#38495e')
  const { page } = admin
  const problems = []
  await demo.scenario('page-title-headings', [admin], async () => {
    await loginAsRoot(page)
    for (const [name, url] of PAGES) {
      await page.goto(url)
      const header = page.locator('h1.page-header__title')
      await expect(header, `${name}: page header`).toBeVisible({ timeout: 10000 })
      // Let the page's own content (lazy-loaded, sometimes fetched) render
      await page.waitForLoadState('networkidle').catch(() => {})
      await page.waitForTimeout(250)
      const title = norm(await header.innerText())
      const h1s = await page.locator('h1').evaluateAll((els) =>
        els.map((el) => ({ text: el.innerText, header: el.classList.contains('page-header__title') })))
      const extraH1 = h1s.filter((h) => !h.header).map((h) => h.text.trim())
      const repeats = (await page.locator('#mainbody h2, #mainbody h3').allInnerTexts())
        .map((t) => t.trim()).filter((t) => norm(t) === title)
      if (h1s.filter((h) => h.header).length !== 1) problems.push(`${name}: ${h1s.length} page-header h1s`)
      if (extraH1.length) problems.push(`${name}: extra <h1> ${JSON.stringify(extraH1)}`)
      if (repeats.length) problems.push(`${name}: repeats the title as ${JSON.stringify(repeats)}`)
      if (SHOWN.has(name)) {
        await demo.step(page, `${name}: the title appears once, in the page header`)
        await demo.show(page.locator('#mainbody'))
      }
    }
    expect(problems).toEqual([])
  })
})
