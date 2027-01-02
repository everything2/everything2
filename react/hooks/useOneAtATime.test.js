import { renderHook } from '@testing-library/react'
import { useOneAtATime } from './useOneAtATime'

describe('useOneAtATime', () => {
  it('ignores a second call until the first is done, also when that failed', async () => {
    let answer
    const action = jest.fn(() => new Promise((resolve, reject) => { answer = { resolve, reject } }))
    const { result } = renderHook(() => useOneAtATime(action))

    const first = result.current('a')
    await result.current('b')
    expect(action.mock.calls).toEqual([['a']])

    answer.reject(new Error('no'))
    await expect(first).rejects.toThrow('no')
    const next = result.current('c')
    answer.resolve('done')
    await expect(next).resolves.toBe('done')
    expect(action.mock.calls).toEqual([['a'], ['c']])
  })
})
