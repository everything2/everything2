import React from 'react'
import { render, screen } from '@testing-library/react'
import '@testing-library/jest-dom'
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
