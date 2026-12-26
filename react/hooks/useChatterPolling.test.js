import { renderHook, act } from '@testing-library/react'
import { useChatterPolling } from './useChatterPolling'
import { useActivityDetection } from './useActivityDetection'

jest.mock('./useActivityDetection')

describe('useChatterPolling after a room change', () => {
  const MINUTE = 60000
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })
  const lastRoom = () => new URL(global.fetch.mock.lastCall[0], 'http://e2').searchParams.get('room')
  const first = [{ message_id: 1, timestamp: '2026-12-26 12:00:00' }]

  beforeEach(() => {
    jest.useFakeTimers()
    useActivityDetection.mockReturnValue({ isActive: true, isRecentlyActive: true, isTabVisible: true })
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => [] }))
  })
  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  const changeRoom = async () => {
    const { rerender } = renderHook(
      ({ room }) => useChatterPolling(MINUTE, MINUTE, true, room, first),
      { initialProps: { room: 10 } }
    )
    await wait(MINUTE)
    expect(lastRoom()).toBe('10')

    rerender({ room: 20 })
    await wait(0)
    expect(lastRoom()).toBe('20')
  }

  it('polls the new room, not the one just left', async () => {
    await changeRoom()
    global.fetch.mockClear()
    await wait(MINUTE)
    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(lastRoom()).toBe('20')
  })

  it('asks for the new room when the tab comes back into view', async () => {
    await changeRoom()
    global.fetch.mockClear()
    await act(async () => { document.dispatchEvent(new Event('visibilitychange')) })
    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(lastRoom()).toBe('20')
  })
})
