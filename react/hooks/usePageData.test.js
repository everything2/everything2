import { renderHook, waitFor, act } from '@testing-library/react'
import { usePageData } from './usePageData'

const answer = (body) => jest.fn(() => Promise.resolve({ json: () => Promise.resolve(body) }))

afterEach(() => { delete global.fetch })

describe('usePageData', () => {
  it('asks the API, leaving out empty parameters, and gives its answer', async () => {
    global.fetch = answer({ success: 1, entries: ['a'] })
    const { result } = renderHook(() => usePageData('/api/x', { page: 0, who: 'C++ & co', none: '', no: null, raw: true, off: false }))
    expect(result.current).toEqual({ data: null, error: null, reload: expect.any(Function) })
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
    expect(result.current).toEqual({ data: null, error: null, reload: expect.any(Function) })
  })

  it('asks again on reload, keeping what it has until the answer', async () => {
    const answers = [{ success: 1, n: 1 }, { success: 1, n: 2 }]
    global.fetch = jest.fn(() => Promise.resolve({ json: () => Promise.resolve(answers.shift()) }))
    const { result } = renderHook(() => usePageData('/api/x', { page: 2 }))
    await waitFor(() => expect(result.current.data?.n).toBe(1))
    act(() => result.current.reload())
    expect(result.current.data.n).toBe(1)
    await waitFor(() => expect(result.current.data.n).toBe(2))
    expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/x?page=2', '/api/x?page=2'])
  })
})
