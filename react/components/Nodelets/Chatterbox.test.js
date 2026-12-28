import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import '@testing-library/jest-dom'
import Chatterbox from './Chatterbox'

// Mock the hooks
jest.mock('../../hooks/useChatterPolling', () => ({
  useChatterPolling: jest.fn()
}))

// Mock child components
jest.mock('../NodeletContainer', () => ({ children, title }) => (
  <div data-testid="nodelet-container">
    <h3>{title}</h3>
    {children}
  </div>
))

jest.mock('../LinkNode', () => ({ type, title, id, display }) => (
  <a href={type ? `/node/${type}/${title}` : `/node/${id}`}>{display || title}</a>
))

jest.mock('../ParseLinks', () => ({ text }) => <span>{text}</span>)

import { useChatterPolling } from '../../hooks/useChatterPolling'

describe('Chatterbox', () => {
  // Mock chatter in API order (newest first, DESC by message_id)
  const mockChatter = [
    {
      message_id: 2,
      msgtext: 'How are you?',
      author_user: { node_id: 456, title: 'otheruser', type: 'user' },
      timestamp: '2025-11-24T12:01:00Z'
    },
    {
      message_id: 1,
      msgtext: 'Hello world',
      author_user: { node_id: 123, title: 'testuser', type: 'user' },
      timestamp: '2025-11-24T12:00:00Z'
    }
  ]

  const mockRefresh = jest.fn()

  beforeEach(() => {
    jest.clearAllMocks()
    global.fetch = jest.fn()
  })

  afterEach(() => {
    global.fetch.mockRestore?.()
  })

  it('renders loading state', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: true,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
    expect(screen.getByText('Loading chatter...')).toBeInTheDocument()
  })

  it('renders chatter messages', () => {
    useChatterPolling.mockReturnValue({
      chatter: mockChatter,
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)

    expect(screen.getByText('Hello world')).toBeInTheDocument()
    expect(screen.getByText('How are you?')).toBeInTheDocument()
    expect(screen.getByText('testuser')).toBeInTheDocument()
    expect(screen.getByText('otheruser')).toBeInTheDocument()
  })

  it('shows a sender in costume by their costume, linking to them (#4673)', () => {
    useChatterPolling.mockReturnValue({
      chatter: [
        {
          message_id: 3,
          msgtext: 'Boo!',
          author_user: { node_id: 456, title: 'otheruser', type: 'user', costume: 'Spooky Ghost' },
          timestamp: '2025-10-31T20:00:00Z'
        },
        {
          message_id: 4,
          msgtext: '/me waves a wand',
          author_user: { node_id: 456, title: 'otheruser', type: 'user', costume: 'Spooky Ghost' },
          timestamp: '2025-10-31T20:00:01Z'
        }
      ],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)

    const links = screen.getAllByText('Spooky Ghost')
    expect(links).toHaveLength(2)
    links.forEach((link) => expect(link).toHaveAttribute('href', '/node/user/otheruser'))
    expect(screen.queryByText('otheruser')).not.toBeInTheDocument()
  })

  it('renders error state', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: 'Network error',
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
    expect(screen.getByText(/Error loading chatter: Network error/)).toBeInTheDocument()
  })

  it('renders empty state', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
    expect(screen.getByText('and all is quiet...')).toBeInTheDocument()
  })

  it('sends message via chatter API', async () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    global.fetch.mockResolvedValueOnce({
      ok: true,
      json: async () => ({ success: true })
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} isGuest={false} />)

    const input = screen.getByPlaceholderText('Type a message...')
    const button = screen.getByText('talk')

    fireEvent.change(input, { target: { value: 'Test message' } })
    fireEvent.click(button)

    await waitFor(() => {
      expect(global.fetch).toHaveBeenCalledWith('/api/chatter/create', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        credentials: 'same-origin',
        body: JSON.stringify({ message: 'Test message' })
      })
    })

    await waitFor(() => {
      expect(mockRefresh).toHaveBeenCalled()
    })

    // Note: Focus restoration tested manually - jsdom doesn't handle focus well
  })

  it('shows borged message when user is borged', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    // Pass a recent timestamp so countdown timer shows
    const currentTime = Math.floor(Date.now() / 1000)
    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} borged={currentTime} numborged={1} />)
    expect(screen.getByText(/You are borged!/)).toBeInTheDocument()
    // A borged member keeps the input for private messages (#4834)
    expect(screen.getByText(/You can still \/msg/)).toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', '/msg <user> <text>')
  })

  it('shows the plain input once the borg is over', () => {
    useChatterPolling.mockReturnValue({ chatter: [], loading: false, error: null, refresh: mockRefresh })
    // numborged 1 is a 7-minute borg; this one started 8 minutes ago
    const started = Math.floor(Date.now() / 1000) - 480
    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} borged={started} numborged={1} />)
    expect(screen.queryByText(/You are borged!/)).not.toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', 'Type a message...')
  })

  it('shows suspension message when user is chat suspended', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} chatSuspended={true} />)
    expect(screen.getByText(/You are currently suspended from public chat/)).toBeInTheDocument()
    expect(screen.getByText(/You can still \/msg/)).toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', '/msg <user> <text>')
  })

  describe('public chatter off (#4868)', () => {
    const quiet = () => useChatterPolling.mockReturnValue({ chatter: [], loading: false, error: null, refresh: mockRefresh })
    const type = (text) => {
      fireEvent.change(screen.getByPlaceholderText('Type a message...'), { target: { value: text } })
      fireEvent.click(screen.getByText('talk'))
    }

    it('shows the chatter-off notice instead of "and all is quiet"', () => {
      quiet()
      render(<Chatterbox showNodelet={true} nodeletIsOpen={true} publicChatterOff={true} />)
      expect(screen.getByText(/You have chatter off/)).toBeInTheDocument()
      expect(screen.queryByText('and all is quiet...')).not.toBeInTheDocument()
    })

    it('stops polling while chatter is off', () => {
      quiet()
      render(<Chatterbox showNodelet={true} nodeletIsOpen={true} publicChatterOff={true} />)
      expect(useChatterPolling.mock.calls[0][2]).toBe(false)
    })

    it('/chatteroff and /chatteron switch the notice without a reload', async () => {
      quiet()
      render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
      expect(screen.getByText('and all is quiet...')).toBeInTheDocument()

      global.fetch.mockResolvedValueOnce({ ok: true, json: async () => ({ success: 1, public_chatter_off: 1 }) })
      type('/chatteroff')
      expect(await screen.findByText(/You have chatter off/)).toBeInTheDocument()

      global.fetch.mockResolvedValueOnce({ ok: true, json: async () => ({ success: 1, public_chatter_off: 0 }) })
      type('/chatteron')
      expect(await screen.findByText('and all is quiet...')).toBeInTheDocument()
      expect(screen.queryByText(/You have chatter off/)).not.toBeInTheDocument()
    })

    it("shows the server's reason when a message isn't posted", async () => {
      quiet()
      render(<Chatterbox showNodelet={true} nodeletIsOpen={true} publicChatterOff={true} />)
      const reason = "Public chatter is off, so your message wasn't posted. Type /chatteron to turn it back on."
      global.fetch.mockResolvedValueOnce({ ok: true, json: async () => ({ success: 0, error: reason }) })
      type('hello')
      expect(await screen.findByText(reason)).toBeInTheDocument()
      expect(screen.getByRole('textbox')).toHaveValue('hello')
    })

    it('keeps what was typed when it could not be sent, and clears it once it is', async () => {
      quiet()
      jest.spyOn(console, 'error').mockImplementation(() => {})
      render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
      global.fetch.mockResolvedValueOnce({ ok: false, status: 502, statusText: 'Bad Gateway' })
      type('/msg bob hi')
      expect(await screen.findByText('Failed to send message')).toBeInTheDocument()
      expect(screen.getByRole('textbox')).toHaveValue('/msg bob hi')
      console.error.mockRestore()

      global.fetch.mockResolvedValueOnce({ ok: true, json: async () => ({ success: 1 }) })
      type('/msg bob hi again')
      expect(await screen.findByText('Message sent')).toBeInTheDocument()
      expect(screen.getByRole('textbox')).toHaveValue('')
    })
  })

  it('does not show input form for guest users', () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} isGuest={true} />)
    expect(screen.getByText('Please log in to use the chatterbox')).toBeInTheDocument()
    expect(screen.queryByPlaceholderText('Type a message...')).not.toBeInTheDocument()
  })

  it('displays messages in chronological order (oldest to newest)', () => {
    useChatterPolling.mockReturnValue({
      chatter: mockChatter, // API returns newest first
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    const { container } = render(<Chatterbox showNodelet={true} nodeletIsOpen={true} />)
    const messages = container.querySelectorAll('.chatter-message')

    // After reversing, first message should be "Hello world" (oldest)
    expect(messages[0]).toHaveTextContent('Hello world')
    // Last message should be "How are you?" (newest)
    expect(messages[1]).toHaveTextContent('How are you?')
  })

  it('routes /flushchatter to the clear endpoint with room scope', async () => {
    useChatterPolling.mockReturnValue({
      chatter: mockChatter,
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    global.fetch.mockResolvedValueOnce({
      ok: true,
      json: async () => ({ success: 1, deleted: 3, scope: 'room' })
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} isGuest={false} />)

    const input = screen.getByPlaceholderText('Type a message...')
    const button = screen.getByText('talk')

    fireEvent.change(input, { target: { value: '/flushchatter' } })
    fireEvent.click(button)

    await waitFor(() => {
      expect(global.fetch).toHaveBeenCalledWith('/api/chatter/clear', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        credentials: 'same-origin',
        body: JSON.stringify({ scope: 'room' })
      })
    })

    await waitFor(() => {
      expect(mockRefresh).toHaveBeenCalled()
    })
  })

  it('routes /flushallchatter (and legacy /clearchatter) to clear with all scope', async () => {
    useChatterPolling.mockReturnValue({
      chatter: mockChatter,
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    for (const cmd of ['/flushallchatter', '/clearchatter']) {
      global.fetch.mockClear()
      global.fetch.mockResolvedValueOnce({
        ok: true,
        json: async () => ({ success: 1, deleted: 5, scope: 'all' })
      })

      const { unmount } = render(<Chatterbox showNodelet={true} nodeletIsOpen={true} isGuest={false} />)
      const input = screen.getByPlaceholderText('Type a message...')
      const button = screen.getByText('talk')

      fireEvent.change(input, { target: { value: cmd } })
      fireEvent.click(button)

      await waitFor(() => {
        expect(global.fetch).toHaveBeenCalledWith('/api/chatter/clear', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json'
          },
          credentials: 'same-origin',
          body: JSON.stringify({ scope: 'all' })
        })
      })

      unmount()
    }
  })

  it('handles a flush 403 error gracefully', async () => {
    useChatterPolling.mockReturnValue({
      chatter: [],
      loading: false,
      error: null,
      refresh: mockRefresh
    })

    const consoleWarnSpy = jest.spyOn(console, 'warn').mockImplementation()

    global.fetch.mockResolvedValueOnce({
      ok: false,
      status: 403
    })

    render(<Chatterbox showNodelet={true} nodeletIsOpen={true} isGuest={false} />)

    const input = screen.getByPlaceholderText('Type a message...')
    const button = screen.getByText('talk')

    fireEvent.change(input, { target: { value: '/flushchatter' } })
    fireEvent.click(button)

    await waitFor(() => {
      expect(consoleWarnSpy).toHaveBeenCalledWith('Chatter flush denied (insufficient privileges)')
    })

    consoleWarnSpy.mockRestore()
  })
})
