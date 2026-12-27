import fs from 'fs'
import path from 'path'
import { renderHook, act, fireEvent } from '@testing-library/react'
import { showTab } from '../test-utils'
import { usePolling } from './usePolling'

const MINUTE = 60000
const EVERY = 2 * MINUTE

describe('usePolling', () => {
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })
  const start = (options = {}, everyMs = EVERY) => {
    const refresh = jest.fn()
    const hook = renderHook((props) => usePolling(refresh, everyMs, props), { initialProps: options })
    return { refresh, ...hook }
  }

  beforeEach(() => { jest.useFakeTimers() })
  afterEach(async () => { await showTab(true); jest.useRealTimers() })

  it('calls at each interval, leaving the first load to the caller', async () => {
    const { refresh } = start()
    expect(refresh).not.toHaveBeenCalled()
    await wait(EVERY)
    expect(refresh).toHaveBeenCalledTimes(1)
    await wait(EVERY)
    expect(refresh).toHaveBeenCalledTimes(2)
  })

  it('stops in a hidden tab, and catches up once on coming back', async () => {
    const { refresh } = start()
    await showTab(false)
    await wait(5 * MINUTE)
    expect(refresh).not.toHaveBeenCalled()
    await showTab(true)
    expect(refresh).toHaveBeenCalledTimes(1)
    await wait(EVERY)
    expect(refresh).toHaveBeenCalledTimes(2)
  })

  it('catches up at once after a long time in another tab', async () => {
    const { refresh } = start()
    await showTab(false)
    await wait(60 * MINUTE)
    await showTab(true)
    expect(refresh).toHaveBeenCalledTimes(1)
  })

  it('stops when nobody has touched the page for ten minutes, until they do', async () => {
    const { refresh } = start()
    await wait(11 * MINUTE)
    const before = refresh.mock.calls.length
    await wait(10 * MINUTE)
    expect(refresh).toHaveBeenCalledTimes(before)
    await act(async () => { fireEvent.keyDown(window) })
    expect(refresh).toHaveBeenCalledTimes(before + 1)
  })

  it('stops while the panel is collapsed, and catches up when it is opened', async () => {
    const { refresh, rerender } = start({ isOpen: false })
    await wait(EVERY)
    await showTab(false)
    await showTab(true)
    expect(refresh).not.toHaveBeenCalled()
    rerender({ isOpen: true })
    expect(refresh).toHaveBeenCalledTimes(1)
  })

  it('never calls while disabled, nor for being enabled', async () => {
    const { refresh, rerender } = start({ enabled: false })
    await wait(EVERY)
    await showTab(false)
    await showTab(true)
    rerender({ enabled: true })
    expect(refresh).not.toHaveBeenCalled()
    await wait(EVERY)
    expect(refresh).toHaveBeenCalledTimes(1)
  })

  it('slows down after a minute without activity, when asked to', async () => {
    const { refresh } = start({ idleEveryMs: 10 * MINUTE }, 45000)
    await wait(45000)
    expect(refresh).toHaveBeenCalledTimes(1)
    await wait(20000) // the minute is up
    await wait(5 * MINUTE)
    expect(refresh).toHaveBeenCalledTimes(1)
  })

  it('calls the function from the latest render', async () => {
    const [old, latest] = [jest.fn(), jest.fn()]
    const { rerender } = renderHook(({ refresh }) => usePolling(refresh, EVERY), { initialProps: { refresh: old } })
    rerender({ refresh: latest })
    await wait(EVERY)
    expect(old).not.toHaveBeenCalled()
    expect(latest).toHaveBeenCalledTimes(1)
  })

  it('stops for good when the component goes away', async () => {
    const { refresh, unmount } = start()
    unmount()
    await wait(EVERY)
    expect(refresh).not.toHaveBeenCalled()
  })
})

// A timer of its own is how a component comes to poll in hidden tabs (#4587)
it('nothing else runs a timer that repeats, except the borg countdown and autosave', () => {
  const root = path.join(__dirname, '..')
  const found = fs.readdirSync(root, { recursive: true })
    .filter((file) => file.endsWith('.js') && !file.endsWith('.test.js'))
    .filter((file) => /setInterval\(/.test(fs.readFileSync(path.join(root, file), 'utf8')))
  expect(found.sort()).toEqual([
    'components/Documents/EditorBeta.js',
    'components/Nodelets/Chatterbox.js',
    'hooks/useActivityDetection.js',
    'hooks/usePolling.js',
  ])
})
