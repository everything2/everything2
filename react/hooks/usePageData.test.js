import { renderHook, waitFor } from '@testing-library/react'
import { usePageData } from './usePageData'

const answer = (body) => jest.fn(() => Promise.resolve({ json: () => Promise.resolve(body) }))

afterEach(() => { delete global.fetch })

describe('usePageData', () => {
  it('asks the API, leaving out empty parameters, and gives its answer', async () => {
    global.fetch = answer({ success: 1, entries: ['a'] })
    const { result } = renderHook(() => usePageData('/api/x', { page: 0, who: 'C++ & co', none: '', no: null, raw: true, off: false }))
    expect(result.current).toEqual({ data: null, error: null })
    await waitFor(() => expect(result.current.data).toEqual({ success: 1, entries: ['a'] }))
    expect(result.current.error).toBeNull()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/x?page=0&who=C%2B%2B+%26+co&raw=1')
  })

  it("gives the API's own error, and the rest of its answer", async () => {
    global.fetch = answer({ success: 0, error: 'Group not found', groups: [1] })
    const { result } = renderHook(() => usePageData('/api/x'))
    await waitFor(() => expect(result.current.error).toBe('Group not found'))
    expect(result.current.data.groups).toEqual([1])
    expect(global.fetch.mock.calls[0][0]).toBe('/api/x')
  })

  it('says so when the request fails', async () => {
    global.fetch = jest.fn(() => Promise.reject(new Error('offline')))
    const { result } = renderHook(() => usePageData('/api/x'))
    await waitFor(() => expect(result.current.error).toMatch(/Could not load this page/))
  })

  it('asks for nothing without a path', () => {
    global.fetch = jest.fn()
    const { result } = renderHook(() => usePageData(null, { who: 'x' }))
    expect(global.fetch).not.toHaveBeenCalled()
    expect(result.current).toEqual({ data: null, error: null })
  })
})
