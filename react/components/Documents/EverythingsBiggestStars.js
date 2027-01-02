import React from 'react'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Everything's Biggest Stars - top users by star count.
 *
 * Fetch-driven (#4546): the Page is a pure gate; this fetches GET /api/everything_s_biggest_stars.
 */
export default function EverythingsBiggestStars() {
  const { data, error } = usePageData('/api/everything_s_biggest_stars')

  if (error) {
    return <div className="biggest-stars"><p className="error-message" role="alert">{error}</p></div>
  }

  if (!data) {
    return <div className="biggest-stars"><Loading /></div>
  }

  const { users = [], limit = 100 } = data

  return (
    <div className="biggest-stars">
      <h3>{limit} Most Starred Noders</h3>

      {users.length === 0 ? (
        <p className="biggest-stars__empty">
          No users with stars found
        </p>
      ) : (
        <ol>
          {users.map((user) => (
            <li key={user.node_id}>
              <a href={`/user/${encodeURIComponent(user.title)}?lastnode_id=`}>
                {user.title}
              </a>
              {' '}({user.stars} star{user.stars !== 1 ? 's' : ''})
            </li>
          ))}
        </ol>
      )}
    </div>
  )
}
