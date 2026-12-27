import { useState, useEffect, useCallback } from 'react'
import { usePolling } from './usePolling'
import { useLatestRequest } from './useLatestRequest'

/**
 * Hook to poll the chatroom API for other users data
 * while someone is looking (usePolling)
 *
 * @param {number} pollIntervalMs - Milliseconds between polls (default: 120000 = 2 minutes)
 * @param {object} initialData - Initial data to use (skips initial API call if provided)
 * @param {boolean} isOpen - Whether the nodelet is expanded; there's no polling while it isn't
 * @param {function} onPolled - Called with each poll's answer
 * @returns {Object} { otherUsersData, loading, error, refresh, setOtherUsersData }
 *   - setOtherUsersData lets callers inject the fresh otherUsersData payload
 *     that POST endpoints (change_room, set_cloaked, create_room) return in
 *     their responses, so we don't need an extra GET round-trip to see the
 *     change reflected in the polled state. A poll already on its way is ignored then.
 */
export const useOtherUsersPolling = (pollIntervalMs = 120000, initialData = null, isOpen = true, onPolled = null) => {
  const [otherUsersData, setOtherUsersData] = useState(initialData)
  const [loading, setLoading] = useState(!initialData)
  const [error, setError] = useState(null)
  const begin = useLatestRequest()

  const injectOtherUsersData = useCallback((data) => {
    begin()
    setOtherUsersData(data)
    setLoading(false)
  }, [begin])

  const fetchOtherUsers = async () => {
    const isLatest = begin()
    try {
      const response = await fetch('/api/chatroom/', {
        headers: {
          'X-Ajax-Idle': '1',
          'Accept': 'application/json'
        },
        credentials: 'same-origin',
        // See useChatterPolling for context (#4061) — same Chromium caching
        // risk applies to any polled GET whose URL doesn't change between
        // refreshes.
        cache: 'no-store'
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      if (!isLatest()) return
      setOtherUsersData(data)
      setLoading(false)
      setError(null)
      onPolled?.(data)
    } catch (err) {
      if (!isLatest()) return
      console.error('Failed to fetch other users:', err)
      setError(err.message)
      setLoading(false)
    }
  }

  // Manual refresh function
  const refresh = () => {
    fetchOtherUsers()
  }

  // Initial fetch - only if no initial data provided
  useEffect(() => {
    if (!initialData) {
      fetchOtherUsers()
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once; usePolling does the rest
  }, [])

  usePolling(fetchOtherUsers, pollIntervalMs, { isOpen })

  return { otherUsersData, loading, error, refresh, setOtherUsersData: injectOtherUsersData }
}
