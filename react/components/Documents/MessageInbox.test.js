import React from 'react'
import { screen } from '@testing-library/react'
import MessageInbox from './MessageInbox'
import { showPage } from '../../test-utils'

const answer = { success: 1, messages: [], inbox_count: 7, archived_count: 2, outbox_count: 3, page_size: 25, bots: [], usergroups: [] }
const show = (page, reply = answer) => showPage(<MessageInbox data={{ type: 'message_inbox', ...page }} user={{ node_id: 5, title: 'me' }} />, '/api/messages/mailbox', reply)
const asked = () => global.fetch.mock.calls.map(([url]) => url)

describe('MessageInbox loading', () => {
  afterEach(() => { delete global.fetch })

  it('opens on the inbox', async () => {
    await show({})
    expect(asked()).toEqual(['/api/messages/mailbox'])
  })

  // Opening on Sent (Message Outbox) showed the Sent count on the Inbox tab (#4873)
  it('opens on Sent for Message Outbox, with each tab its own count', async () => {
    const { container } = await show({ defaultTab: 'outbox' })
    expect(asked()).toEqual(['/api/messages/mailbox?outbox=1'])
    const counts = [...container.querySelectorAll('.message-inbox-tab-count')].map((n) => n.textContent)
    expect(counts).toEqual(['(7)', '(3)'])
  })

  it('shows why not', async () => {
    await show({}, { success: 0, error: 'Not today' })
    expect(screen.getByText('Not today')).toHaveClass('error-message')
  })
})
