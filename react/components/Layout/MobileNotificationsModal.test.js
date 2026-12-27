import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import { showTab } from '../../test-utils'
import MobileNotificationsModal from './MobileNotificationsModal'

jest.mock('../ParseLinks', () => ({ text }) => <span>{text}</span>)

describe('MobileNotificationsModal', () => {
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })

  beforeEach(() => {
    jest.useFakeTimers()
    jest.spyOn(console, 'error').mockImplementation(() => {})
  })
  afterEach(() => { jest.useRealTimers(); jest.restoreAllMocks(); delete global.fetch })

  it('keeps refreshing when reopened after a failed load', async () => {
    global.fetch = jest.fn(async () => ({ ok: false, status: 500 }))
    const { rerender } = render(<MobileNotificationsModal isOpen onClose={() => {}} />)
    await wait(0)

    global.fetch.mockImplementation(async () => ({ ok: true, json: async () => ({ notifications: [] }) }))
    rerender(<MobileNotificationsModal isOpen={false} onClose={() => {}} />)
    rerender(<MobileNotificationsModal isOpen onClose={() => {}} />)
    await wait(0)

    global.fetch.mockClear()
    await wait(120000)
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it("doesn't bring back a dismissed one when an older poll answers late", async () => {
    const answer = (notifications) => ({ ok: true, json: async () => ({ notifications }) })
    const cooled = { notified_id: 7, text: 'Someone cooled your writeup' }
    global.fetch = jest.fn(async () => answer([cooled]))
    render(<MobileNotificationsModal isOpen onClose={() => {}} />)
    await wait(0)
    let answerPoll
    global.fetch.mockImplementation((url) => (url.endsWith('dismiss')
      ? Promise.resolve(answer([]))
      : new Promise((resolve) => { answerPoll = resolve })))
    await wait(120000)
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /dismiss/i })) })
    await act(async () => answerPoll(answer([cooled])))
    expect(screen.queryByText(cooled.text)).toBeNull()
  })

  it('asks for nothing in a hidden tab, and catches up on coming back', async () => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ notifications: [] }) }))
    render(<MobileNotificationsModal isOpen onClose={() => {}} />)
    await wait(0)
    global.fetch.mockClear()
    await showTab(false)
    await wait(300000)
    expect(global.fetch).not.toHaveBeenCalled()
    await showTab(true)
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })
})
