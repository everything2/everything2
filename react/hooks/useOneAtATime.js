import { useRef } from 'react'

/**
 * For something that shouldn't be asked for again before it's answered, like a vote: a second
 * click of a double click does nothing.
 *
 *   const vote = useOneAtATime(async (weight) => { ... })
 */
export const useOneAtATime = (action) => {
  const busy = useRef(false)
  return async (...args) => {
    if (busy.current) return
    busy.current = true
    try {
      return await action(...args)
    } finally {
      busy.current = false
    }
  }
}
