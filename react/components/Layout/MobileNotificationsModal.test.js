import React from 'react'
import { render, act } from '@testing-library/react'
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
})
