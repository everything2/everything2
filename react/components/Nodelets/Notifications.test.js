import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import '@testing-library/jest-dom'
import { showTab } from '../../test-utils'
import Notifications from './Notifications'

jest.mock('../NodeletContainer', () => ({ children }) => <div>{children}</div>)
jest.mock('../ParseLinks', () => ({ text }) => <span>{text}</span>)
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
    await showTab(false)
    await showTab(true)
    expect(screen.getByText(cooled.text)).toBeInTheDocument()
  })

  it('fills in when the page data arrives later', () => {
    const { rerender } = showEmpty()
    rerender(<Notifications nodeletIsOpen notificationsData={{ notifications: [cooled] }} />)
    expect(screen.getByText(cooled.text)).toBeInTheDocument()
  })

  it('can dismiss a notification that arrived later', async () => {
    showEmpty()
    await showTab(false)
    await showTab(true)

    global.fetch.mockImplementation(async () => answer({ notifications: [] }))
    await act(async () => { fireEvent.click(screen.getByTitle('dismiss notification')) })
    expect(global.fetch).toHaveBeenLastCalledWith('/api/notifications/dismiss', expect.objectContaining({
      body: JSON.stringify({ notified_id: 7 })
    }))
    expect(screen.getByText('No new notifications')).toBeInTheDocument()
  })

  it("doesn't bring back a dismissed one when an older poll answers late", async () => {
    render(<Notifications nodeletIsOpen notificationsData={{ notifications: [cooled] }} />)
    let answerPoll
    global.fetch.mockImplementation((url) => (url.endsWith('dismiss')
      ? Promise.resolve(answer({ notifications: [] }))
      : new Promise((resolve) => { answerPoll = resolve })))
    await act(async () => { await jest.advanceTimersByTimeAsync(120000) })
    await act(async () => { fireEvent.click(screen.getByTitle('dismiss notification')) })
    await act(async () => answerPoll(answer({ notifications: [cooled] })))
    expect(screen.getByText('No new notifications')).toBeInTheDocument()
  })
})
