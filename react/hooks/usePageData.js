import { useState, useEffect, useCallback } from 'react'
import api from '../utils/api'

const LOAD_ERROR = 'Could not load this page. Please try again.'

/**
 * A page's data from its API, for pages whose server side is a pure gate.
 *
 *   const { data, error, reload } = usePageData('/api/topic_archive', { startat: 50 })
 *
 * data is null until the answer arrives. error is the API's own message when it refuses
 * (success: 0), or a general one when the request fails; data is still the whole answer then,
 * for pages that show something beside the error. Empty parameters aren't sent, and a null path
 * asks for nothing. reload() asks again, after a change; the page keeps what it has until the answer.
 */
export const usePageData = (path, params = {}) => {
  const asked = JSON.stringify(params)
  const [answer, setAnswer] = useState({ data: null, error: null })
  const [times, setTimes] = useState(0)
  const reload = useCallback(() => setTimes((n) => n + 1), [])

  useEffect(() => {
    if (!path) return undefined
    let cancelled = false
    // no-store: reload() asks for the same address, and mustn't be answered with the last copy
    api.get(path, JSON.parse(asked), { cache: 'no-store' })
      .then((data) => ({ data, error: data.success ? null : data.error || LOAD_ERROR }))
      .catch(() => ({ data: null, error: LOAD_ERROR }))
      .then((next) => { if (!cancelled) setAnswer(next) })
    return () => { cancelled = true }
  }, [path, asked, times])

  return { ...answer, reload }
}

export default usePageData
