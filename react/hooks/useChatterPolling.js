import { useState, useEffect, useRef } from 'react'
import { usePolling } from './usePolling'
import { useLatestRequest } from './useLatestRequest'

/**
 * Hook to poll the chatter API for new messages
 * less often when the user is idle, and not when nobody is looking (usePolling)
 *
 * @param {number} activeIntervalMs - Milliseconds between polls when user is active (default: 45000)
 * @param {number} idleIntervalMs - Milliseconds between polls when user is idle (default: 120000)
 * @param {boolean} nodeletIsOpen - Whether the nodelet is expanded (default: true)
 * @param {number} currentRoom - Current room ID to detect room changes (default: null)
 * @param {array} initialChatter - Initial chatter messages to use (skips initial API call if provided)
 * @returns {Object} { chatter, loading, error, refresh } - Chatter state and refresh function
 */
export const useChatterPolling = (activeIntervalMs = 45000, idleIntervalMs = 120000, nodeletIsOpen = true, currentRoom = null, initialChatter = null) => {
  const [chatter, setChatter] = useState(initialChatter || [])
  const [loading, setLoading] = useState(!initialChatter)
  const [error, setError] = useState(null)
  const lastTimestamp = useRef(null)
  const previousRoom = useRef(currentRoom)
  // Where the user is now. Callers can hold on to an older refresh() across a room change.
  const room = useRef(currentRoom)
  const begin = useLatestRequest()

  // Before the other effects, which fetch
  useEffect(() => { room.current = currentRoom }, [currentRoom])

  // Set initial timestamp from initialChatter if provided
  useEffect(() => {
    if (initialChatter && initialChatter.length > 0) {
      lastTimestamp.current = initialChatter[0].timestamp
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- only what the page came with
  }, [])

  const fetchChatter = async (isInitial = false) => {
    // Only the latest request counts. An answer that arrives after a newer request was made may be
    // for the room just left, and the newer one asks for all it has anyway.
    const isLatest = begin()
    // Without a time to ask from, it's everything
    const full = isInitial || !lastTimestamp.current

    try {
      // Build URL with optional since parameter for incremental updates
      let url = '/api/chatter/'
      const params = new URLSearchParams()

      if (!full) {
        params.append('since', lastTimestamp.current)
      } else {
        params.append('limit', '30')
      }

      // Add room parameter if provided (including 0 for "outside")
      if (room.current !== null && room.current !== undefined) {
        params.append('room', room.current)
      }

      if (params.toString()) {
        url += '?' + params.toString()
      }

      const response = await fetch(url, {
        headers: {
          'X-Ajax-Idle': '1',
          'Accept': 'application/json'
        },
        credentials: 'same-origin',
        // Chromium aggressively caches GETs when the URL is identical
        // across polls (e.g. when `since` hasn't advanced because no new
        // messages arrived) — Firefox doesn't, which is why the bug only
        // showed there (#4061). no-store keeps the response out of disk
        // *and* memory cache; the server doesn't set Cache-Control.
        cache: 'no-store'
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      if (!isLatest()) return

      if (full) {
        // Initial load: replace all chatter
        setChatter(data)
        if (data.length > 0) {
          lastTimestamp.current = data[0].timestamp
        }
      } else {
        // Incremental update: prepend new messages
        if (data.length > 0) {
          setChatter((prev) => [...data, ...prev])
          lastTimestamp.current = data[0].timestamp
        }
      }

      setLoading(false)
      setError(null)
    } catch (err) {
      if (!isLatest()) return
      console.error('Failed to fetch chatter:', err)
      setError(err.message)
      setLoading(false)
    }
  }

  // Manual refresh function
  const refresh = () => {
    fetchChatter(true)
  }

  // Initial fetch - only if no initial data provided
  useEffect(() => {
    if (!initialChatter) {
      fetchChatter(true)
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once; usePolling does the rest
  }, [])

  usePolling(() => fetchChatter(false), activeIntervalMs, { idleEveryMs: idleIntervalMs, isOpen: nodeletIsOpen })

  // Room change detection: refresh immediately when user changes rooms
  useEffect(() => {
    if (currentRoom !== null && previousRoom.current !== null && currentRoom !== previousRoom.current) {
      // Room changed from one room to another - fetch new chatter immediately. The time of the old
      // room's last message says nothing about this one, for any request until this is answered.
      lastTimestamp.current = null
      fetchChatter(true)
    } else if (currentRoom !== null && previousRoom.current === null) {
      // Room just became available (was null, now has value) - fetch with room filter
      fetchChatter(true)
    }
    previousRoom.current = currentRoom
    // eslint-disable-next-line react-hooks/exhaustive-deps -- only on a room change; fetchChatter reads refs, so any render's copy will do
  }, [currentRoom])

  return { chatter, loading, error, refresh }
}
