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

  describe('answers that arrive late', () => {
    // Each request waits until the test answers it
    const slowServer = () => {
      const waiting = []
      global.fetch = jest.fn((url) => new Promise((resolve) => {
        waiting.push({ url, answer: (body) => act(async () => { resolve({ ok: true, json: async () => body }) }) })
      }))
      return waiting
    }
    const start = () => renderHook(
      ({ room }) => useChatterPolling(MINUTE, MINUTE, true, room, first),
      { initialProps: { room: 10 } }
    )
    const said = (id) => ({ message_id: id, timestamp: `2026-12-26 12:00:0${id}` })

    it('leaves out what was said in the room just left', async () => {
      const waiting = slowServer()
      const { result, rerender } = start()
      await wait(MINUTE) // asks about room 10
      rerender({ room: 20 })
      await waiting[1].answer([said(5)]) // room 20
      await waiting[0].answer([said(4)]) // room 10, too late
      expect(result.current.chatter).toEqual([said(5)])
    })

    it('has all of the new room when another request overtakes the first one', async () => {
      const waiting = slowServer()
      const { result, rerender } = start()
      rerender({ room: 20 })
      await act(async () => { document.dispatchEvent(new Event('visibilitychange')) })
      await waiting[1].answer([said(5), said(2)])
      await waiting[0].answer([said(5), said(2)])
      expect(result.current.chatter).toEqual([said(5), said(2)])
      expect(waiting.map(({ url }) => url)).toEqual(Array(2).fill('/api/chatter/?limit=30&room=20'))
    })

    it('does not show a message twice when two requests overlap', async () => {
      const waiting = slowServer()
      const { result } = start()
      await wait(MINUTE)
      await act(async () => { result.current.refresh() })
      await waiting[1].answer([said(4), ...first])
      await waiting[0].answer([said(4)])
      expect(result.current.chatter).toEqual([said(4), ...first])
    })

    it('refreshes the current room even when called from before the change', async () => {
      const { result, rerender } = start()
      const { refresh } = result.current
      rerender({ room: 20 })
      await act(async () => { refresh() })
      expect(lastRoom()).toBe('20')
    })
  })
})
