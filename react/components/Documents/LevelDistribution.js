import React from 'react'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Level Distribution - Active users at each level
 * Styles in CSS: .level-distribution__*
 *
 * Fetch-driven (#4546): the Page is a pure gate; this fetches GET /api/level_distribution.
 */
export default function LevelDistribution() {
  const { data, error } = usePageData('/api/level_distribution')

  if (error) {
    return <div className="level-distribution"><p className="error-message" role="alert">{error}</p></div>
  }

  if (!data) {
    return <div className="level-distribution"><Loading /></div>
  }

  const { levels = [] } = data

  return (
    <div className="level-distribution">
      <p>
        The following shows the number of active E2 users at each level (based on users logged in over the last month).
      </p>

      {levels.length === 0 ? (
        <p className="level-distribution__empty">
          No active users found
        </p>
      ) : (
        <table className="level-distribution__table">
          <thead>
            <tr>
              <th className="level-distribution__th">
                Level
              </th>
              <th className="level-distribution__th">
                Title
              </th>
              <th className="level-distribution__th level-distribution__th--right">
                Number of Users
              </th>
            </tr>
          </thead>
          <tbody>
            {levels.map((levelData, index) => (
              <tr
                key={levelData.level}
                className={index % 2 === 0 ? 'level-distribution__row--even' : 'level-distribution__row--odd'}
              >
                <td className="level-distribution__td">
                  {levelData.level}
                </td>
                <td className="level-distribution__td">
                  {levelData.title}
                </td>
                <td className="level-distribution__td level-distribution__td--right">
                  {levelData.count}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  )
}
