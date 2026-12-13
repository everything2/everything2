import { renderHook, waitFor } from '@testing-library/react'
import useWeblogGroups, { resetWeblogGroups } from './useWeblogGroups'

describe('useWeblogGroups', () => {
  beforeEach(() => {
    resetWeblogGroups()
    global.fetch = jest.fn().mockResolvedValue({
      json: () => Promise.resolve({ success: 1, groups: [{ node_id: 5, title: 'E2science' }] })
    })
  })
  afterEach(() => {
    delete global.fetch
  })

  it("returns the viewer's usergroups", async () => {
    const { result } = renderHook(() => useWeblogGroups(true))
    expect(result.current).toBeNull()
    await waitFor(() => expect(result.current).toEqual([{ node_id: 5, title: 'E2science' }]))
    expect(global.fetch).toHaveBeenCalledWith('/api/weblog/available', expect.anything())
  })

  it('fetches once for every writeup on the page', async () => {
    const first = renderHook(() => useWeblogGroups(true))
    const second = renderHook(() => useWeblogGroups(true))
    await waitFor(() => expect(first.result.current).not.toBeNull())
    await waitFor(() => expect(second.result.current).not.toBeNull())
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it('fetches nothing when not enabled', async () => {
    const { result } = renderHook(() => useWeblogGroups(false))
    await new Promise((r) => setTimeout(r, 0))
    expect(result.current).toBeNull()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('treats a failed lookup as no groups, and tries again next time', async () => {
    global.fetch = jest.fn().mockRejectedValueOnce(new Error('offline')).mockResolvedValue({
      json: () => Promise.resolve({ success: 1, groups: [{ node_id: 6, title: 'edev' }] })
    })
    const first = renderHook(() => useWeblogGroups(true))
    await waitFor(() => expect(first.result.current).toEqual([]))
    const second = renderHook(() => useWeblogGroups(true))
    await waitFor(() => expect(second.result.current).toEqual([{ node_id: 6, title: 'edev' }]))
  })
})
