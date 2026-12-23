import { useState, useEffect, useRef } from 'react'
import { useActivityDetection } from './useActivityDetection'

/**
 * Hook to poll the chatroom API for other users data
 * Uses activity detection to pause polling when user is inactive
 *
 * @param {number} pollIntervalMs - Milliseconds between polls (default: 120000 = 2 minutes)
 * @param {object} initialData - Initial data to use (skips initial API call if provided)
 * @param {boolean} isOpen - Whether the nodelet is expanded; there's no polling while it isn't
 * @returns {Object} { otherUsersData, loading, error, refresh, setOtherUsersData }
 *   - setOtherUsersData lets callers inject the fresh otherUsersData payload
 *     that POST endpoints (change_room, set_cloaked, create_room) return in
 *     their responses, so we don't need an extra GET round-trip to see the
 *     change reflected in the polled state.
 */
export const useOtherUsersPolling = (pollIntervalMs = 120000, initialData = null, isOpen = true) => {
  const [otherUsersData, setOtherUsersData] = useState(initialData)
  const [loading, setLoading] = useState(!initialData)
  const [error, setError] = useState(null)
  const { isActive, isTabVisible } = useActivityDetection(10)
  const pollInterval = useRef(null)
  const wentStale = useRef(false) // collapsed for a while: refresh when it's opened

  const fetchOtherUsers = async () => {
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
      setOtherUsersData(data)
      setLoading(false)
      setError(null)
    } catch (err) {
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
  }, [])

  // Polling effect
  useEffect(() => {
    // Only poll if:
    // 1. User is active (not idle for 10+ minutes)
    // 2. This is the active tab (multi-tab detection)
    // 3. Not currently loading
    // 4. The nodelet is expanded
    const shouldPoll = isActive && isTabVisible && !loading && isOpen

    if (!isOpen) wentStale.current = true

    if (shouldPoll) {
      if (wentStale.current) {
        wentStale.current = false
        fetchOtherUsers()
      }
      pollInterval.current = setInterval(() => {
        fetchOtherUsers()
      }, pollIntervalMs)
    } else {
      if (pollInterval.current) {
        clearInterval(pollInterval.current)
        pollInterval.current = null
      }
    }

    return () => {
      if (pollInterval.current) {
        clearInterval(pollInterval.current)
        pollInterval.current = null
      }
    }
  }, [isActive, isTabVisible, loading, pollIntervalMs, isOpen])

  return { otherUsersData, loading, error, refresh, setOtherUsersData }
}
