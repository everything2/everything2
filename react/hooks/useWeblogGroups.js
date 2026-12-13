import { useEffect, useState } from 'react'

// The usergroups the viewer can post a writeup to (GET /api/weblog/available), fetched once per
// page and shared by every writeup on it. Writeup Tools uses it to know whether a member has
// anything to do there (#4874).
let pending = null

export const fetchWeblogGroups = () => {
  if (!pending) {
    pending = Promise.resolve()
      .then(() => fetch('/api/weblog/available', { credentials: 'same-origin' }))
      .then((res) => res.json())
      .then((data) => (data && data.success && Array.isArray(data.groups) ? data.groups : []))
      .catch(() => {
        pending = null // let a later writeup try again
        return []
      })
  }
  return pending
}

// For tests
export const resetWeblogGroups = () => {
  pending = null
}

// Returns null until known, then an array. Fetches nothing unless enabled.
const useWeblogGroups = (enabled) => {
  const [groups, setGroups] = useState(null)
  useEffect(() => {
    if (!enabled) return undefined
    let live = true
    fetchWeblogGroups().then((found) => {
      if (live) setGroups(found)
    })
    return () => {
      live = false
    }
  }, [enabled])
  return groups
}

export default useWeblogGroups
