import React from 'react'
import { act, render, screen, fireEvent, waitFor } from '@testing-library/react'
import { Mailbox } from './MessageInbox'
import { mockApi, openAt } from '../../test-utils'

// The mailbox starts from the page's answer, its message list and counts included; network calls
// fire only on interaction (tab change -> reload, archive -> POST). Mock MessageList to surface
// the messages it receives + an archive trigger, so we unit-test MessageInbox's orchestration
// (seeding, the archive round-trip, tab-driven reload) without MessageList's own rendering.
jest.mock('../MessageList', () => (props) => (
  <div data-testid="mlist" data-count={String(props.messages.length)}>
    {props.messages[0] && (
      <>
        <button onClick={() => props.onArchive(props.messages[0].message_id)}>archive-first</button>
        {props.messages[1] && <button onClick={() => props.onArchive(props.messages[1].message_id)}>archive-second</button>}
        <button onClick={() => props.onReply(props.messages[0])}>reply-first</button>
      </>
    )}
  </div>
))
// Heavy sibling children aren't under test here; stub them to inert nodes.
jest.mock('../MessageModal', () => (props) => (props.isOpen ? (
  <div data-testid="compose" data-send-as={String(props.sendAsUser)}>
    <button onClick={() => props.onSendAsChange(77)}>as the bot</button>
    <button onClick={() => props.onSendAsChange(null)}>as myself</button>
    <button onClick={() => props.onSend('alice', 'hello')}>send</button>
  </div>
) : null))
jest.mock('../ConfirmActionModal', () => () => null)
jest.mock('../UserSearchInput', () => () => null)

const inboxData = (overrides = {}) => ({
  page_size: 25,
  messages: [
    { message_id: 101, author: { title: 'alice', node_id: 1 }, msgtext: 'hi there', tstamp: '2020-01-01 00:00:00' },
    { message_id: 102, author: { title: 'bob', node_id: 2 }, msgtext: 'yo', tstamp: '2020-01-02 00:00:00' },
  ],
  inbox_count: 2,
  archived_count: 1,
  outbox_count: 0,
  bots: [],
  usergroups: [],
  ...overrides,
})
const MessageInbox = ({ data, tab = 'inbox' }) => <Mailbox defaultTab={tab} data={data} currentUser={{ node_id: 5, title: 'me' }} />

describe('MessageInbox', () => {
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  it('seeds the message list + inbox count from data (no mount fetch)', () => {
    global.fetch = jest.fn()
    render(<MessageInbox data={inboxData()} />)
    expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '2')
    // inbox tab badge reflects the seeded count
    expect(screen.getByText('(2)')).toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('archives a message: POSTs the action and drops it from the list', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: true }) })
    render(<MessageInbox data={inboxData()} />)
    fireEvent.click(screen.getByRole('button', { name: 'archive-first' }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith(
        '/api/messages/101/action/archive',
        expect.objectContaining({ method: 'POST' })
      )
    )
    // message removed locally and the active-tab count decremented
    await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '1'))
    expect(screen.getByText('(1)')).toBeInTheDocument()
  })

  describe('with more pages', () => {
    const page = (from, count) => Array.from({ length: count }, (_, i) => ({ message_id: from + i, author: { title: 'alice', node_id: 1 }, msgtext: 'hi', tstamp: '2020-01-01 00:00:00' }))
    const lists = () => global.fetch.mock.calls.map(([url]) => String(url)).filter((url) => /^\/api\/messages\/\?/.test(url))
    const serve = (count, answer) => {
      global.fetch = jest.fn(async (url) => ({ ok: true, json: async () => (/count/.test(url) ? { count } : /action/.test(url) ? { success: 1 } : answer) }))
    }

    it('moves the next messages up when one is archived', async () => {
      serve(59, page(102, 25))
      render(<MessageInbox data={inboxData({ messages: page(101, 25), inbox_count: 60 })} />)
      fireEvent.click(screen.getByRole('button', { name: 'archive-first' }))
      await waitFor(() => expect(lists()).toEqual(['/api/messages/?limit=25']))
      await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '25'))
    })

    it('goes back a page when the last one is empty', async () => {
      serve(26, page(126, 1))
      render(<MessageInbox data={inboxData({ messages: page(101, 25), inbox_count: 26 })} />)
      fireEvent.click(screen.getAllByRole('button', { name: /Next/ })[0])
      await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '1'))
      serve(25, page(101, 25))
      fireEvent.click(screen.getByRole('button', { name: 'archive-first' }))
      await waitFor(() => expect(lists()).toEqual(['/api/messages/?limit=25']))
      await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '25'))
      expect(screen.queryByText(/Page \d/)).toBeNull()
    })
  })

  it('sends as whoever "Send as" shows', async () => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ success: 1 }) }))
    render(<MessageInbox data={inboxData({ bots: [{ node_id: 77, title: 'Virgil' }] })} />)
    fireEvent.click(screen.getByRole('button', { name: 'reply-first' }))
    const sent = async (as) => {
      global.fetch.mockClear()
      fireEvent.click(screen.getByRole('button', { name: as }))
      fireEvent.click(screen.getByRole('button', { name: 'send' }))
      await waitFor(() => expect(global.fetch).toHaveBeenCalled())
      return JSON.parse(global.fetch.mock.calls[0][1].body)
    }
    expect(await sent('as the bot')).toEqual({ for: 'alice', message: 'hello', send_as: 77 })
    expect(await sent('as myself')).toEqual({ for: 'alice', message: 'hello' })
  })

  it('switching to the Sent tab reloads via /api/messages/ with the outbox flag', async () => {
    // tab change -> loadMessages: one messages fetch + three count fetches
    global.fetch = jest.fn((url) =>
      Promise.resolve({
        ok: true,
        json: async () => (String(url).includes('/count') ? { count: 0 } : []),
      })
    )
    render(<MessageInbox data={inboxData()} />)
    fireEvent.click(screen.getByRole('button', { name: /sent/i }))

    await waitFor(() => expect(global.fetch).toHaveBeenCalled())
    const messagesCall = global.fetch.mock.calls
      .map((c) => String(c[0]))
      .find((u) => u.startsWith('/api/messages/?'))
    expect(messagesCall).toBeTruthy()
    expect(messagesCall).toContain('outbox=1')
  })
})

describe('MessageInbox opened from a link', () => {
  const bot = { node_id: 77, title: 'Webster 1913', requiredGroup: 'Content Editors' }
  const answers = {
    '/api/messages/': [{ message_id: 5, author: { title: 'carol', node_id: 3 }, msgtext: 'for the bot', tstamp: '2020-01-01 00:00:00' }],
    '/api/messages/count': { count: 1 },
    // as the server does: names starting with it, an exact match first
    '/api/node_search': (url) => ({ success: 1, results: [{ node_id: 3, title: 'Carol D', type: 'user' }, { node_id: 4, title: 'nobody2', type: 'user' }]
      .filter(({ title }) => title.toLowerCase().startsWith(new URLSearchParams(url.split('?')[1]).get('q'))) })
  }
  const asked = (fetch) => fetch.mock.calls.map((c) => c[0]).find((url) => url.startsWith('/api/messages/?'))
  afterEach(() => { delete global.fetch; openAt() })

  it('?spy_user= opens the inbox of a bot the viewer may use, never flashing their own', async () => {
    openAt('?spy_user=Webster%201913')
    const fetch = mockApi(answers)
    render(<MessageInbox data={inboxData({ bots: [bot] })} />)
    expect(screen.queryByTestId('mlist')?.getAttribute('data-count')).not.toBe('2')
    await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '1'))
    expect(asked(fetch)).toBe('/api/messages/?limit=25&for_user=77')
    expect(screen.getByText(/Webster 1913's Inbox/)).toBeInTheDocument()
  })

  it("a reply from a bot's inbox starts out as the bot", async () => {
    openAt('?spy_user=Virgil')
    mockApi({ '/api/messages/': inboxData().messages, '/api/messages/count': { count: 2 } })
    render(<MessageInbox data={inboxData({ bots: [{ node_id: 77, title: 'Virgil' }] })} />)
    fireEvent.click(await screen.findByRole('button', { name: 'reply-first' }))
    expect(screen.getByTestId('compose')).toHaveAttribute('data-send-as', '77')
  })

  it("?spy_user= with a name that isn't one of theirs shows their own", () => {
    openAt('?spy_user=root')
    const fetch = mockApi(answers)
    render(<MessageInbox data={inboxData({ bots: [bot] })} />)
    expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '2')
    expect(fetch).not.toHaveBeenCalled()
  })

  it("?fromuser= shows that sender's messages, on Sent as the recipient", async () => {
    openAt('?fromuser=carol%20d')
    const fetch = mockApi(answers)
    const { unmount } = render(<MessageInbox data={inboxData()} />)
    await waitFor(() => expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '1'))
    expect(asked(fetch)).toBe('/api/messages/?limit=25&from_user=3')
    unmount()

    fetch.mockClear()
    render(<MessageInbox tab="outbox" data={inboxData()} />)
    await waitFor(() => expect(asked(fetch)).toBe('/api/messages/?limit=25&outbox=1&to_user=3'))
  })

  it('?fromuser= with an unknown name filters nothing', async () => {
    openAt('?fromuser=nobody')
    const fetch = mockApi(answers)
    render(<MessageInbox data={inboxData()} />)
    await waitFor(() => expect(asked(fetch)).toBe('/api/messages/?limit=25'))
  })
})

describe('two messages archived before either is answered', () => {
  afterEach(() => { delete global.fetch })

  it('are both gone', async () => {
    const answers = []
    global.fetch = jest.fn(() => new Promise((resolve) => answers.push(() => resolve({ ok: true, json: async () => ({ success: true }) }))))
    render(<MessageInbox data={inboxData()} />)
    fireEvent.click(screen.getByRole('button', { name: 'archive-first' }))
    fireEvent.click(screen.getByRole('button', { name: 'archive-second' }))
    expect(answers).toHaveLength(2)
    await act(async () => { answers[0](); answers[1]() })
    expect(screen.getByTestId('mlist')).toHaveAttribute('data-count', '0')
  })
})
