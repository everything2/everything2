import React from 'react'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * RecalculatedUsers - Display users who have run Recalculate XP
 * Styles in CSS: .recalculated-users__*
 */
const RecalculatedUsers = () => {
  const { data, error } = usePageData('/api/xp/recalculated')

  if (error) return <div className="recalculated-users"><p>{error}</p></div>
  if (!data) return <div className="recalculated-users"><Loading /></div>

  const { users } = data
  const count = users.length

  return (
    <div className="recalculated-users">
      <div className="recalculated-users__header">
        <h2 className="recalculated-users__title">Users who have run Recalculate XP</h2>
        <div className="recalculated-users__count">{count} user{count !== 1 ? 's' : ''} found</div>
      </div>

      {users.length === 0 ? (
        <div className="recalculated-users__empty-message">
          No users have run the Recalculate XP function yet.
        </div>
      ) : (
        <ol className="recalculated-users__list">
          {users.map((user) => (
            <li key={user.node_id} className="recalculated-users__list-item">
              <a
                href={`/user/${encodeURIComponent(user.title)}`}
                title={user.title}
                className="recalculated-users__user-link"
              >
                {user.title}
              </a>
              <span className="recalculated-users__stats">
                - Level: {user.level} - XP: {user.xp.toLocaleString()}
              </span>
            </li>
          ))}
        </ol>
      )}
    </div>
  )
}

export default RecalculatedUsers
