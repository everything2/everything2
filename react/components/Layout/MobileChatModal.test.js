import React from 'react'
import { render, screen, act, fireEvent } from '@testing-library/react'
import '@testing-library/jest-dom'
import { showTab } from '../../test-utils'
import MobileChatModal from './MobileChatModal'

jest.mock('../LinkNode', () => ({ type, title, display }) => <a href={`/node/${type}/${title}`}>{display || title}</a>)
jest.mock('../ParseLinks', () => ({ text }) => <span>{text}</span>)

const member = { node_id: 5, title: 'testuser' }
const open = (props) => render(<MobileChatModal isOpen onClose={() => {}} user={member} {...props} />)

describe('MobileChatModal input', () => {
  beforeEach(() => {
    global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve([]) }))
  })

  it('gives a member the input', () => {
    open()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', 'Type a message...')
  })

  // Borged and chat-suspended members can still send private messages (#4834)
  it('keeps the input for a borged member, for /msg', () => {
    open({ isBorged: true })
    expect(screen.getByText(/You are borged.*You can still \/msg/)).toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', '/msg <user> <text>')
  })

  it('keeps the input for a chat-suspended member, for /msg', () => {
    open({ chatSuspended: true })
    expect(screen.getByText(/suspended from public chat.*You can still \/msg/)).toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveAttribute('placeholder', '/msg <user> <text>')
  })

  it('gives a guest no input', () => {
    open({ isGuest: true })
    expect(screen.queryByRole('textbox')).not.toBeInTheDocument()
    expect(screen.getByText('Please log in to chat')).toBeInTheDocument()
  })
})

describe('MobileChatModal answers', () => {
  const send = async (text, answer) => {
    global.fetch = jest.fn((url) => Promise.resolve({
      ok: true, json: () => Promise.resolve(url === '/api/chatter/create' ? answer : [])
    }))
    open()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: text } })
    await act(async () => { fireEvent.submit(screen.getByRole('textbox').closest('form')) })
  }

  it.each([
    ['/msg bob hi', { success: 1 }, 'Message sent', ''],
    ['/help', { success: 1 }, 'Help sent to your messages', ''],
    ['/macro hi', { success: 1, info: "Macro 'hi' executed (1 message(s) sent)" }, "Macro 'hi' executed (1 message(s) sent)", ''],
    ['/msg gods hi', { success: 1, warning: 'Message sent, but 1 user is blocking you' }, 'Message sent, but 1 user is blocking you', ''],
    ['/roll', { success: 0, error: 'Nothing was posted. Usage: /roll 3d6' }, 'Nothing was posted. Usage: /roll 3d6', '/roll']
  ])('says what %s did', async (text, answer, shown, left) => {
    await send(text, answer)
    expect(screen.getByText(shown)).toBeInTheDocument()
    expect(screen.getByRole('textbox')).toHaveValue(left)
  })

  it('says nothing extra about what shows in the room', async () => {
    await send('hello', { success: 1 })
    expect(screen.queryByRole('status')).not.toBeInTheDocument()
  })
})

describe('MobileChatModal as a dialog', () => {
  const escape = () => fireEvent.keyDown(document.activeElement, { key: 'Escape', code: 'Escape' })

  beforeEach(() => {
    global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve([]) }))
  })

  it('closes with Escape, but not while something is being typed, and not from the backdrop', async () => {
    const onClose = jest.fn()
    open({ onClose })
    await act(async () => {})
    expect(screen.getByRole('dialog', { name: 'Chat' })).toHaveFocus()

    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'hel' } })
    escape()
    fireEvent.click(document.querySelector('.modal-overlay'))
    expect(onClose).not.toHaveBeenCalled()

    fireEvent.change(screen.getByRole('textbox'), { target: { value: '' } })
    escape()
    expect(onClose).toHaveBeenCalledTimes(1)
  })
})

// The drawer shows the room as the Chatterbox nodelet does (#4931)
describe('MobileChatModal chatter', () => {
  const chatter = [
    { message_id: 2, msgtext: '/sanctify bob', author_user: { node_id: 7, title: 'alice' }, timestamp: '2026-12-19 12:00:00' },
    { message_id: 1, msgtext: '/immolate bob', author_user: { node_id: 7, title: 'alice' }, timestamp: '2026-12-19 11:59:00' },
  ]
  beforeEach(() => {
    global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve(chatter) }))
  })

  it('shows /sanctify and /fireball as the nodelet does', async () => {
    open({ initialChatter: chatter })
    expect(await screen.findByText(/has been SANCTIFIED!/)).toBeInTheDocument()
    expect(screen.getByText(/IMMOLATES!!!/)).toBeInTheDocument()
    expect(screen.queryByText(/\/sanctify/)).not.toBeInTheDocument()
  })
})

describe('MobileChatModal polling', () => {
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })
  const chatterCalls = () => global.fetch.mock.calls.filter(([url]) => url.startsWith('/api/chatter/')).length

  beforeEach(() => {
    jest.useFakeTimers()
    jest.spyOn(console, 'error').mockImplementation(() => {})
  })
  afterEach(() => { jest.useRealTimers(); jest.restoreAllMocks() })

  it('keeps refreshing when reopened after a failed load', async () => {
    const modal = (isOpen) => <MobileChatModal isOpen={isOpen} onClose={() => {}} user={member} />
    global.fetch = jest.fn(async () => ({ ok: false, status: 500 }))
    const { rerender } = render(modal(true))
    await wait(0)

    global.fetch.mockImplementation(async () => ({ ok: true, json: async () => [] }))
    rerender(modal(false))
    rerender(modal(true))
    await wait(0)

    global.fetch.mockClear()
    await wait(30000)
    expect(chatterCalls()).toBe(1)
  })

  it('stops after a failed load, and starts again when Retry works', async () => {
    global.fetch = jest.fn(async () => ({ ok: false, status: 500 }))
    open()
    await wait(0)
    global.fetch.mockClear()
    await wait(60000)
    expect(chatterCalls()).toBe(0)

    global.fetch.mockImplementation(async () => ({ ok: true, json: async () => [] }))
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Retry' })) })
    expect(chatterCalls()).toBe(1)
    await wait(30000)
    expect(chatterCalls()).toBe(2)
  })

  it('asks for nothing in a hidden tab, and catches up on coming back', async () => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => [] }))
    open()
    await wait(0)
    global.fetch.mockClear()
    await showTab(false)
    await wait(300000)
    expect(chatterCalls()).toBe(0)
    await showTab(true)
    expect(chatterCalls()).toBe(1)
  })
})
