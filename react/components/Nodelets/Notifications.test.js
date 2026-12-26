import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import '@testing-library/jest-dom'
import Notifications from './Notifications'

jest.mock('../NodeletContainer', () => ({ children }) => <div>{children}</div>)
jest.mock('../ParseLinks', () => ({ text }) => <span>{text}</span>)
jest.mock('../../hooks/useActivityDetection', () => ({
  useActivityDetection: () => ({ isActive: true, isTabVisible: true })
}))

const cooled = { notified_id: 7, text: 'Someone cooled your writeup' }
const answer = (body) => ({ ok: true, json: async () => body })

describe('Notifications', () => {
  beforeEach(() => {
    jest.useFakeTimers()
    global.fetch = jest.fn(async () => answer({ notifications: [cooled] }))
  })
  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  const showEmpty = () => {
    const nodelet = render(<Notifications nodeletIsOpen />)
    expect(screen.getByText('No notifications configured')).toBeInTheDocument()
    return nodelet
  }

  // The page came without notifications, then a poll finds some (#4611)
  it('fills in from the first poll when it started empty', async () => {
    showEmpty()
    await act(async () => { await jest.advanceTimersByTimeAsync(120000) })
    expect(screen.getByText(cooled.text)).toBeInTheDocument()
  })

  it('fills in when the tab comes back into view', async () => {
    showEmpty()
    await act(async () => { document.dispatchEvent(new Event('visibilitychange')) })
    expect(screen.getByText(cooled.text)).toBeInTheDocument()
  })

  it('fills in when the page data arrives later', () => {
    const { rerender } = showEmpty()
    rerender(<Notifications nodeletIsOpen notificationsData={{ notifications: [cooled] }} />)
    expect(screen.getByText(cooled.text)).toBeInTheDocument()
  })

  it('can dismiss a notification that arrived later', async () => {
    showEmpty()
    await act(async () => { document.dispatchEvent(new Event('visibilitychange')) })

    global.fetch.mockImplementation(async () => answer({ notifications: [] }))
    await act(async () => { fireEvent.click(screen.getByTitle('dismiss notification')) })
    expect(global.fetch).toHaveBeenLastCalledWith('/api/notifications/dismiss', expect.objectContaining({
      body: JSON.stringify({ notified_id: 7 })
    }))
    expect(screen.getByText('No new notifications')).toBeInTheDocument()
  })
})
