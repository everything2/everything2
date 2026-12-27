import { renderHook, act } from '@testing-library/react'
import { useOtherUsersPolling } from './useOtherUsersPolling'
import { useActivityDetection } from './useActivityDetection'

jest.mock('./useActivityDetection')

describe('useOtherUsersPolling', () => {
  const MINUTE = 60000
  const room = (n) => ({ currentRoomId: n, rooms: [] })
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })
  const start = (isOpen = true, initial = room(0)) => renderHook(
    ({ open }) => useOtherUsersPolling(MINUTE, initial, open),
    { initialProps: { open: isOpen } }
  )

  beforeEach(() => {
    jest.useFakeTimers()
    useActivityDetection.mockReturnValue({ isActive: true, isTabVisible: true })
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => room(global.fetch.mock.calls.length) }))
  })
  afterEach(() => { jest.useRealTimers(); jest.restoreAllMocks(); delete global.fetch })

  it('uses what the page came with, then asks once per interval', async () => {
    const { result } = start()
    expect(result.current.otherUsersData).toEqual(room(0))
    expect(global.fetch).not.toHaveBeenCalled()
    await wait(MINUTE)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/chatroom/')
    expect(result.current.otherUsersData).toEqual(room(1))
    await wait(MINUTE)
    expect(global.fetch).toHaveBeenCalledTimes(2)
  })

  it('asks straight away when the page came with nothing', async () => {
    const { result } = start(true, null)
    expect(result.current.loading).toBe(true)
    await wait(0)
    expect(result.current).toMatchObject({ loading: false, otherUsersData: room(1) })
  })

  it('asks nothing while collapsed (#4674), and catches up when opened', async () => {
    const { result, rerender } = start(false)
    await wait(5 * MINUTE)
    expect(global.fetch).not.toHaveBeenCalled()

    rerender({ open: true })
    await wait(0)
    expect(result.current.otherUsersData).toEqual(room(1))
    await wait(MINUTE)
    expect(global.fetch).toHaveBeenCalledTimes(2)

    rerender({ open: false })
    await wait(5 * MINUTE)
    expect(global.fetch).toHaveBeenCalledTimes(2)
  })

  it('asks nothing while the member is away', async () => {
    useActivityDetection.mockReturnValue({ isActive: false, isTabVisible: true })
    start()
    await wait(5 * MINUTE)
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it("doesn't undo a change with a poll that was already on its way", async () => {
    let answer
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    const { result } = start()
    await wait(MINUTE)
    act(() => result.current.setOtherUsersData(room(7)))
    await act(async () => answer({ ok: true, json: async () => room(0) }))
    expect(result.current.otherUsersData).toEqual(room(7))
  })

  it('keeps the last list when a request fails, and says so', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {})
    global.fetch = jest.fn(async () => ({ ok: false, status: 500, statusText: 'Oops' }))
    const { result } = start()
    await wait(MINUTE)
    expect(result.current).toMatchObject({ otherUsersData: room(0), error: 'HTTP 500: Oops' })
  })
})
