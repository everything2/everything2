import { useState, useEffect, useCallback } from 'react'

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
  const query = new URLSearchParams(
    Object.entries(params).filter(([, value]) => value !== '' && value !== null && value !== undefined && value !== false)
      .map(([name, value]) => [name, value === true ? '1' : String(value)])
  ).toString()
  const url = path && `${path}${query ? `?${query}` : ''}`
  const [answer, setAnswer] = useState({ data: null, error: null })
  const [asked, setAsked] = useState(0)
  const reload = useCallback(() => setAsked((times) => times + 1), [])

  useEffect(() => {
    if (!url) return undefined
    let cancelled = false
    // no-store: reload() asks for the same address, and mustn't be answered with the last copy
    fetch(url, { credentials: 'same-origin', cache: 'no-store', headers: { Accept: 'application/json' } })
      .then((response) => response.json())
      .then((data) => ({ data, error: data.success ? null : data.error || LOAD_ERROR }))
      .catch(() => ({ data: null, error: LOAD_ERROR }))
      .then((next) => { if (!cancelled) setAnswer(next) })
    return () => { cancelled = true }
  }, [url, asked])

  return { ...answer, reload }
}

export default usePageData
