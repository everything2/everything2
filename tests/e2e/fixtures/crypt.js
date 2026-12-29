const { expect } = require('@playwright/test')
const demo = require('./demo')

/**
 * Open The Node Crypt and look for a deleted node by its title, which has to be the only one with that in it. The
 * list shows the newest hundred nodes, so this is how an admin gets to any other. Returns its link.
 */
async function findInCrypt(page, title) {
  await page.goto('/title/The%20Node%20Crypt')
  await page.getByLabel('Title contains:').fill(title)
  await demo.click(page.getByRole('button', { name: 'Find', exact: true }))
  await expect(page.locator('.node-crypt__list-table tbody tr'), 'only what was looked for').toHaveCount(1, { timeout: 10000 })
  const entry = page.locator('.node-crypt__list-table a', { hasText: title })
  await expect(entry).toHaveCount(1)
  return entry
}

module.exports = { findInCrypt }
