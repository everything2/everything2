const { test, expect } = require('@playwright/test')
const { loginAs } = require('./fixtures/auth')
const demo = require('./fixtures/demo')

/**
 * Editing a podcast and an e2client: the links saved on the edit page are the ones visitors
 * follow from the node.
 *
 * Users: root (edits "Test Podcast Episode"), genericdev (author of "Test E2 Client"); both pw
 * "blah". The harness puts both nodes' links back to empty afterwards (dev seeds have none),
 * and no other spec touches these nodes.
 * Watch: `./tools/e2e-demo.sh podcast-client-edit`.
 */
const PERL = 'docker exec e2devapp perl -I/var/everything/ecore -I/var/libraries/lib/perl5 -MEverything -e'
const clearLinks = (title, type, fields) =>
  `${PERL} 'initEverything("everything"); my $n = $DB->getNode("${title}", "${type}"); ` +
  `$n->{$_} = undef for qw(${fields}); $DB->updateNode($n, -1); print "cleared ${fields}"'`

const save = async (page, button) => {
  const saved = page.waitForResponse((r) => r.url().includes('/api/') && r.request().method() === 'POST', { timeout: 10000 })
  await demo.click(button)
  return (await saved).json()
}

test('a podcast editor sets the download link', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const editor = await demo.actor(browser, 'root (podcast editor)', '#38495e')
  const { page } = editor
  const link = `https://example.com/e2-show-${Date.now()}.mp3`
  const cleanup = async () => {
    await demo.shell(editor, clearLinks('Test Podcast Episode', 'podcast', 'link'), 'puts the podcast link back', { result: (o) => o.trim() })
  }

  await demo.scenario('podcast-client-edit-podcast', [editor], async () => {
    await loginAs(page, 'root', 'blah')
    await page.goto('/') // warm worker

    await demo.step(page, 'opens the podcast edit page')
    await page.goto('/node/podcast/Test Podcast Episode?displaytype=edit')
    const input = page.locator('.podcast-edit__field', { hasText: 'MP3 Link' }).locator('input')
    await expect(input).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'enters the MP3 link and saves')
    await input.fill(link)
    const result = await save(page, page.locator('.podcast-edit__submit-button'))
    expect(result.success, result.error).toBeTruthy()
    const done = page.locator('.podcast-edit__success')
    await expect(done).toContainText('saved', { timeout: 10000 })
    await demo.show(done)

    await demo.step(page, 'opens the podcast')
    await page.goto('/node/podcast/Test Podcast Episode')
    const download = page.locator('.podcast__download-link')
    await expect(download, 'the podcast links its MP3').toHaveAttribute('href', link, { timeout: 10000 })
    await demo.show(download)
  }, { cleanup })
})

test('a client author sets the home page and download links', async ({ browser }) => {
  test.setTimeout(demo.DEMO ? 150000 : 60000)
  const author = await demo.actor(browser, 'genericdev (client author)', '#2f6f8f')
  const { page } = author
  const home = `https://example.com/e2-client-${Date.now()}`
  const download = 'irc://irc.example.net/e2client'
  const cleanup = async () => {
    await demo.shell(author, clearLinks('Test E2 Client', 'e2client', 'homeurl dlurl'), 'puts the client links back', { result: (o) => o.trim() })
  }

  await demo.scenario('podcast-client-edit-client', [author], async () => {
    await loginAs(page, 'genericdev', 'blah')
    await page.goto('/') // warm worker

    await demo.step(page, 'opens the client edit page')
    await page.goto('/node/e2client/Test E2 Client?displaytype=edit')
    const homeInput = page.locator('.e2client-edit__field', { hasText: 'Home URL' }).locator('input')
    const dlInput = page.locator('.e2client-edit__field', { hasText: 'Download URL' }).locator('input')
    await expect(homeInput).toBeVisible({ timeout: 10000 })

    await demo.step(page, 'enters the home page and download links and saves')
    await homeInput.fill(home)
    await dlInput.fill(download)
    const result = await save(page, page.getByRole('button', { name: /Save Changes/ }))
    expect(result.success, result.error).toBeTruthy()
    const done = page.locator('.e2client-edit__message--success')
    await expect(done).toContainText('saved', { timeout: 10000 })
    await demo.show(done)

    await demo.step(page, 'opens the client')
    await page.goto('/node/e2client/Test E2 Client')
    const links = page.locator('a.e2client__url-link')
    await expect(links.nth(0), 'the client links its home page').toHaveAttribute('href', home, { timeout: 10000 })
    await expect(links.nth(1), 'and its download').toHaveAttribute('href', download)
    await demo.show(page.locator('.e2client__url-section'))
  }, { cleanup })
})
