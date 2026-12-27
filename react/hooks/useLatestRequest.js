import { useCallback, useRef } from 'react'

/**
 * For a panel that is filled by more than one request (a poll, a click), so that a late answer
 * can't undo a newer one.
 *
 *   const begin = useLatestRequest()
 *   const isLatest = begin()          // before asking
 *   const data = await ask()
 *   if (isLatest()) setMessages(data)
 *
 * Call begin() too when something else fills the panel: anything asked before then is out of date.
 */
export const useLatestRequest = () => {
  const latest = useRef(0)
  return useCallback(() => {
    const request = ++latest.current
    return () => request === latest.current
  }, [])
}
