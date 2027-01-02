import React from 'react'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * UserStatistics - Display user activity statistics
 *
 * Fetch-driven (#4546): the Page is a pure gate; this fetches GET /api/user_statistics.
 * Admin-only: the restricted-superdoc gate lives in the API, which returns
 * success:0/state:'permission' to non-admins.
 */
const UserStatistics = () => {
  const { data, error } = usePageData('/api/user_statistics')

  if (error) {
    return <div className="user-statistics"><p className="error-message" role="alert">{data?.state ? 'This page is restricted to administrators.' : error}</p></div>
  }

  if (!data) {
    return <div className="user-statistics"><Loading /></div>
  }

  const {
    total_users = 0,
    users_ever_logged_in = 0,
    users_last_24h = 0,
    users_last_week = 0,
    users_last_2weeks = 0,
    users_last_4weeks = 0
  } = data

  const stats = [
    { value: total_users, label: 'total users registered' },
    { value: users_ever_logged_in, label: 'unique users logged in ever' },
    { value: users_last_4weeks, label: 'users logged in within the last 4 weeks' },
    { value: users_last_2weeks, label: 'users logged in within the last 2 weeks' },
    { value: users_last_week, label: 'users logged in within the last week' },
    { value: users_last_24h, label: 'users logged in within the last 24 hours' }
  ]

  return (
    <div className="user-statistics">
      <table>
        <tbody>
          {stats.map((stat, idx) => (
            <tr key={idx}>
              <td className="user-statistics__value-cell">
                <strong>{Number(stat.value).toLocaleString()}</strong>
              </td>
              <td>{stat.label}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

export default UserStatistics
