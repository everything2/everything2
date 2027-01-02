import React, { useState, useEffect, useCallback } from 'react'
import PollDisplay from '../Poll/PollDisplay'
import api from '../../utils/api'
import Loading from '../Loading'

/**
 * EverythingPollArchive - Browse closed/completed polls
 * Styles in CSS: .poll-archive__*
 *
 * Features:
 * - List closed polls with results
 * - Pagination
 * - Simple display-only (no voting or admin actions)
 */
const EverythingPollArchive = () => {
  const [polls, setPolls] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)
  const [startat, setStartat] = useState(0)
  const [hasMore, setHasMore] = useState(false)

  const limit = 10

  const fetchPolls = useCallback(async () => {
    setLoading(true)
    setError(null)

    try {
      const result = await api.get(`/api/polls/list?status=closed&startat=${startat}&limit=${limit}`)

      if (result.success) {
        setPolls(result.polls)
        setHasMore(result.has_more)
      } else {
        setError(result.error || 'Failed to load polls')
      }
    } catch (err) {
      setError('Network error: ' + err.message)
    }

    setLoading(false)
  }, [startat])

  useEffect(() => {
    fetchPolls()
  }, [fetchPolls])

  const handlePrevious = () => {
    if (startat >= limit) {
      setStartat(startat - limit)
    }
  }

  const handleNext = () => {
    if (hasMore) {
      setStartat(startat + limit)
    }
  }

  return (
    <div className="poll-archive">
      {/* Error message */}
      {error && <div className="poll-archive__error">{error}</div>}

      {/* Loading state */}
      {loading && <Loading as="div" what="polls" className="poll-archive__loading" />}

      {/* Polls list */}
      {!loading && (
        <>
          {polls.length === 0 ? (
            <div className="poll-archive__loading">No polls found in the archive.</div>
          ) : (
            <ul className="poll-archive__list">
              {polls.map((poll) => (
                <li key={poll.poll_id} className="poll-archive__list-item">
                  <PollDisplay
                    poll={poll}
                    showStatus={false}
                    isOwnPage={false}
                    canEdit={false}
                  />
                </li>
              ))}
            </ul>
          )}

          {/* Pagination */}
          {(startat > 0 || hasMore) && (
            <div className="poll-archive__pagination">
              {startat > 0 && (
                <>
                  <a href="#" onClick={(e) => { e.preventDefault(); handlePrevious() }} className="poll-archive__link">
                    previous
                  </a>
                  {' '}
                </>
              )}
              {hasMore && (
                <a href="#" onClick={(e) => { e.preventDefault(); handleNext() }} className="poll-archive__link">
                  next
                </a>
              )}
            </div>
          )}
        </>
      )}
    </div>
  )
}

export default EverythingPollArchive
