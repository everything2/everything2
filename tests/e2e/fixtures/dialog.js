/**
 * Answer an open ConfirmActionModal: answerDialog(page, 'Delete Draft', 'Delete').
 * Returns once it has closed.
 */
const { expect } = require('@playwright/test')
const demo = require('./demo')

async function answerDialog(page, title, button) {
  const dialog = page.getByRole('dialog', { name: title })
  await expect(dialog).toBeVisible({ timeout: 10000 })
  await demo.click(dialog.getByRole('button', { name: button, exact: true }))
  await expect(dialog).toHaveCount(0, { timeout: 10000 })
}

module.exports = { answerDialog }
