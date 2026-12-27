import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import SuperMailbox from './SuperMailbox'

const show = async (answer) => {
  mockApi({ '/api/super_mailbox': answer })
  const view = render(<SuperMailbox />)
  expect(view.container).toHaveTextContent(/^Loading\.\.\.$/)
  await screen.findByText(answer.error || /One stop check/)
  return view
}
const bot = (user_id, username, message_count) => ({ user_id, username, message_count })

afterEach(() => { delete global.fetch })

describe('SuperMailbox', () => {
  it('names every mailbox, and links those with messages', async () => {
    const { container } = await show({ success: 1, bots: [bot(1, 'Cool Man Eddie', 1), bot(2, 'EDB', 0), bot(3, 'Klaproth', 5)] })
    expect(container).toHaveTextContent('You can see messages for: Cool Man Eddie, EDB and Klaproth')
    expect(screen.getAllByRole('listitem').map((item) => item.textContent)).toEqual(['Cool Man Eddie has 1 message', 'Klaproth has 5 messages'])
    expect(screen.getByRole('link', { name: '1 message' })).toHaveAttribute('href', '/?node=Message%20Inbox&spy_user=Cool%20Man%20Eddie')
  })

  it('says so when there are none', async () => {
    const { container } = await show({ success: 1, bots: [bot(2, 'EDB', 0)] })
    expect(container).toHaveTextContent('You can see messages for: EDB')
    expect(screen.getAllByRole('listitem').map((item) => item.textContent)).toEqual(['No messages'])
  })

  it.each([
    'Configuration error: bot inboxes setting not found',
    'Restricted area. You are not allowed in here. Leave now or suffer the consequences.',
  ])("shows only the API's reason: %s", async (error) => {
    const { container } = await show({ success: 0, error })
    expect(container.textContent).toBe(error)
  })
})
