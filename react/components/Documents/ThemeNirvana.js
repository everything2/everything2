import React from 'react'
import { usePageData } from '../../hooks/usePageData'

/**
 * ThemeNirvana - Popular stylesheets browser
 *
 * Displays list of stylesheets for the zen theme in order of popularity.
 * Users can view their current style, test other styles, and access
 * customization tools.
 *
 * Styles in CSS: .theme-nirvana__*
 */
const ThemeNirvana = ({ user }) => {
  const { data, error } = usePageData('/api/customstyle/popular')
  const isGuest = !!user?.guest

  const handleClearStyle = async (e) => {
    e.preventDefault()
    try {
      const res = await fetch('/api/customstyle/clear', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { Accept: 'application/json' },
      })
      const result = res.ok ? await res.json() : null
      if (result && result.success) {
        window.location.reload()
      }
    } catch (err) {
      // leave the page as-is on failure
    }
  }

  if (error) return <div className="theme-nirvana"><p>{error}</p></div>
  if (!data) return <div className="theme-nirvana"><p>Loading...</p></div>

  const { stylesheets, current_style, has_custom_style } = data

  return (
    <div className="theme-nirvana">
      <p className="theme-nirvana__intro">
        The following is a list of <a href="/title/stylesheet" className="theme-nirvana__link">stylesheets</a> for
        the <a href="/title/zen%20theme" className="theme-nirvana__link">zen theme</a> in order of popularity.
        You can find additional zen themes on <a href="/title/The%20Catwalk" className="theme-nirvana__link">The Catwalk</a>.
      </p>

      {current_style && (
        <div className="theme-nirvana__current-style">
          Your current stylesheet is{' '}
          <a href={`/node/${current_style.node_id}`} className="theme-nirvana__link">
            {current_style.title}
          </a>.
        </div>
      )}

      {has_custom_style ? (
        <div className="theme-nirvana__custom-warning">
          <p>
            Note that you have customised your style using the{' '}
            <a href="/title/style%20defacer" className="theme-nirvana__link">style defacer</a> or{' '}
            <a href="/title/ekw%20Shredder" className="theme-nirvana__link">ekw Shredder</a>,
            which is going to affect the formatting of any stylesheet you choose. If that's not
            what you want, you can reset it:
          </p>
          <button type="button" className="theme-nirvana__clear-button" onClick={handleClearStyle}>
            Clear my custom style
          </button>
        </div>
      ) : (
        <p className="theme-nirvana__intro">
          You can also customise your stylesheet at the{' '}
          <a href="/title/style%20defacer" className="theme-nirvana__link">style defacer</a>.
        </p>
      )}

      <table className="theme-nirvana__table">
        <thead>
          <tr>
            <th className="theme-nirvana__th">Stylesheet Name</th>
            <th className="theme-nirvana__th theme-nirvana__th--center">Author</th>
            <th className="theme-nirvana__th theme-nirvana__th--right">Number of Users</th>
            <th className="theme-nirvana__th theme-nirvana__th--narrow">&nbsp;</th>
          </tr>
        </thead>
        <tbody>
          {stylesheets.map((style, idx) => {
            const isOdd = idx % 2 === 1
            const tdClass = `theme-nirvana__td${isOdd ? ' theme-nirvana__td--odd' : ''}`

            return (
              <tr key={style.node_id}>
                <td className={tdClass}>
                  <a href={`/node/${style.node_id}`} className="theme-nirvana__link">
                    {style.title}
                  </a>
                </td>
                <td className={`${tdClass} theme-nirvana__td--center`}>
                  {style.author ? (
                    <a href={`/node/${style.author.node_id}`} className="theme-nirvana__link">
                      {style.author.title}
                    </a>
                  ) : (
                    <span className="theme-nirvana__no-author">—</span>
                  )}
                </td>
                <td className={`${tdClass} theme-nirvana__td--right`}>
                  {style.is_default ? '[default]' : style.user_count}
                </td>
                <td className={tdClass}>
                  {!isGuest && (
                    <a
                      href={`/title/Settings?trytheme=${style.node_id}`}
                      className="theme-nirvana__test-link"
                    >
                      [ test ]
                    </a>
                  )}
                </td>
              </tr>
            )
          })}
        </tbody>
      </table>
    </div>
  )
}

export default ThemeNirvana
