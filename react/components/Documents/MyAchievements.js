import React, { useEffect, useState } from 'react'
import { renderE2Content } from '../Editor/E2HtmlSanitizer'
import { usePageData } from '../../hooks/usePageData'

/**
 * MyAchievements - the member's earned and available achievements
 * Styles in CSS: .my-achievements__*
 *
 * Each achievement's display is staff-written HTML that can hold [bracket] links, so it
 * goes through renderE2Content like other node text.
 *
 * The page shows the current list (GET /api/achievements), and on opening asks the server to check
 * for anything newly earned (POST /api/achievements/check) and shows the updated list.
 */
const MyAchievements = () => {
  const { data, error } = usePageData('/api/achievements')
  const [checked, setChecked] = useState(null)
  const [awarded, setAwarded] = useState(0)

  useEffect(() => {
    let cancelled = false
    fetch('/api/achievements/check', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      credentials: 'same-origin'
    })
      .then((res) => (res.ok ? res.json() : null))
      .then((result) => {
        if (cancelled || !result || !result.success) return
        setChecked(result)
        setAwarded((result.awarded || []).length)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  const list = checked || data
  if (!checked && error) return <div className="error-message">{error}</div>
  if (!list) return <p>Loading...</p>
  const { achieved = [], unachieved = [], achieved_count, total_count } = list

  return (
    <div className="my-achievements">
      {awarded > 0 && (
        <p className="my-achievements__new">
          You just earned {awarded === 1 ? 'a new achievement' : `${awarded} new achievements`}!
        </p>
      )}

      <p>
        You have reached <strong>{achieved_count}</strong> out of a total of{' '}
        <strong>{total_count}</strong> achievements:
      </p>

      {achieved.length > 0 && (
        <ul className="my-achievements__list my-achievements__list--earned">
          {achieved.map((achievement) => (
            <li key={achievement.id} dangerouslySetInnerHTML={{ __html: renderE2Content(achievement.display || '').html }} />
          ))}
        </ul>
      )}

      <h3 className="my-achievements__heading">Achievements Left To Reach</h3>

      {unachieved.length > 0 ? (
        <ul className="my-achievements__list my-achievements__list--left">
          {unachieved.map((achievement) => (
            <li key={achievement.id} dangerouslySetInnerHTML={{ __html: renderE2Content(achievement.display || '').html }} />
          ))}
        </ul>
      ) : (
        <p className="my-achievements__no-achievements">
          <em>You've earned all available achievements!</em>
        </p>
      )}
    </div>
  )
}

export default MyAchievements
