import { useEffect, useRef } from 'react'
import { useActivityDetection } from './useActivityDetection'

/**
 * Call refresh() every so often, but only while someone is looking: not in a hidden tab, not after
 * ten minutes without a click, key or scroll, and not while the panel it fills is collapsed. When
 * they look again it's called at once, to catch up. The first load is the caller's own business.
 *
 *   usePolling(loadMessages, 120000, { isOpen: props.nodeletIsOpen })
 *
 * @param {function} refresh - always the one from the latest render, so it needn't be memoized
 * @param {number} everyMs - milliseconds between calls
 * @param {boolean} options.isOpen - whether the panel is expanded (default: true)
 * @param {boolean} options.enabled - false to poll not at all, and not catch up later (default: true)
 * @param {number} options.idleEveryMs - the interval after a minute without activity (default: everyMs)
 */
export const usePolling = (refresh, everyMs, { isOpen = true, enabled = true, idleEveryMs = everyMs } = {}) => {
  const { isActive, isRecentlyActive, isTabVisible } = useActivityDetection(10)
  const watched = isOpen && isActive && isTabVisible
  const interval = isRecentlyActive ? everyMs : idleEveryMs
  const latest = useRef(refresh)
  const behind = useRef(false)

  // Before the other effects, which call it
  useEffect(() => { latest.current = refresh })

  useEffect(() => {
    if (!enabled) return
    if (!watched) {
      behind.current = true
    } else if (behind.current) {
      behind.current = false
      latest.current()
    }
  }, [enabled, watched])

  useEffect(() => {
    if (!enabled || !watched) return undefined
    const timer = setInterval(() => latest.current(), interval)
    return () => clearInterval(timer)
  }, [enabled, watched, interval])
}
