import React from 'react'
import { fireEvent, render, screen } from '@testing-library/react'
import MobileBottomNav from './MobileBottomNav'

jest.mock('./MobileInboxModal', () => () => null)
jest.mock('./MobileChatModal', () => () => null)
jest.mock('./MobileNotificationsModal', () => () => null)
jest.mock('../../utils/randomNode', () => ({ goToRandomNode: jest.fn() }))

const member = { node_id: 5, title: 'testuser', guest: false }
const guest = { node_id: 779713, title: 'Guest User', guest: true }
const openDiscover = () => fireEvent.click(screen.getByRole('button', { name: 'Discover' }))

describe('MobileBottomNav', () => {
  it('gives members Write, Discover, Chat, Inbox and Notify', () => {
    render(<MobileBottomNav user={member} />)
    for (const name of ['Write', 'Discover', 'Chat', 'Inbox', 'Notify']) {
      expect(screen.getByText(name)).toBeInTheDocument()
    }
  })

  it('gives guests Discover and Sign In', () => {
    render(<MobileBottomNav user={guest} />)
    expect(screen.getByText('Discover')).toBeInTheDocument()
    expect(screen.getByText('Sign In')).toBeInTheDocument()
    expect(screen.queryByText('Chat')).not.toBeInTheDocument()
  })

  describe('"Your nodelets" in Discover (#4871)', () => {
    it('opens the nodelets drawer and closes Discover', () => {
      const onShowNodelets = jest.fn()
      render(<MobileBottomNav user={member} onShowNodelets={onShowNodelets} />)
      openDiscover()
      fireEvent.click(screen.getByRole('link', { name: 'Your nodelets' }))
      expect(onShowNodelets).toHaveBeenCalledTimes(1)
      expect(screen.queryByRole('heading', { name: 'Discover' })).not.toBeInTheDocument()
    })

    it('is not offered to guests', () => {
      render(<MobileBottomNav user={guest} onShowNodelets={jest.fn()} />)
      openDiscover()
      expect(screen.getByRole('heading', { name: 'Discover' })).toBeInTheDocument()
      expect(screen.queryByRole('link', { name: 'Your nodelets' })).not.toBeInTheDocument()
    })

    it('is left out when there is no drawer to open', () => {
      render(<MobileBottomNav user={member} />)
      openDiscover()
      expect(screen.getByRole('link', { name: 'Random Node' })).toBeInTheDocument()
      expect(screen.queryByRole('link', { name: 'Your nodelets' })).not.toBeInTheDocument()
    })
  })
})
