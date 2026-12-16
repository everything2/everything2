import React from 'react'
import { render } from '@testing-library/react'
import MessageInbox from './MessageInbox'
import fixture from '../../__fixtures__/pagestate/message_inbox.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('MessageInbox (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<MessageInbox data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<MessageInbox data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Opening on Sent (Message Outbox) showed the Sent count on the Inbox tab (#4873)
describe('MessageInbox tab counts', () => {
  const data = {
    type: 'message_inbox',
    defaultTab: 'outbox',
    inbox: { messages: [], count: 7, archivedCount: 2 },
    outbox: { messages: [], count: 3, archivedCount: 0 },
  }

  it('shows each tab its own count when opening on Sent', () => {
    const { container } = render(<MessageInbox data={data} e2={{}} user={{ node_id: 5, title: 'me' }} />)
    const counts = [...container.querySelectorAll('.message-inbox-tab-count')].map((n) => n.textContent)
    expect(counts).toEqual(['(7)', '(3)'])
  })
})
