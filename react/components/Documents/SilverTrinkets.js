import React from 'react'
import LinkNode from '../LinkNode'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Silver Trinkets - Display user's sanctity (silver trinkets received)
 * Styles in CSS: .silver-trinkets__*
 *
 * Shows your own sanctity; admins can look someone else's up (?username=).
 */
const SilverTrinkets = ({ user }) => {
  const isAdmin = !!user?.admin
  const username = isAdmin ? urlParams().text('username') : ''
  const own = usePageData('/api/user/sanctity')
  const lookup = usePageData(username ? '/api/user/sanctity' : null, { username })

  if (own.error) return <div className="silver-trinkets"><p>{own.error}</p></div>
  if (!own.data) return <div className="silver-trinkets"><Loading /></div>

  const sanctity = own.data.sanctity
  const lookupResult = lookup.data?.success ? lookup.data : null

  return (
    <div className="silver-trinkets">
      <div className="silver-trinkets__message">
        {sanctity <= 0 ? (
          <em>You are not feeling very special right now.</em>
        ) : (
          <>
            You feel validated -- every day, your fellow users look upon you and approve -- you have
            collected {sanctity} of their{' '}
            <LinkNode title="sanctify" type="document" display="Silver Trinkets" />
          </>
        )}
      </div>

      {isAdmin && (
        <div className="silver-trinkets__admin-box">
          <h3 className="silver-trinkets__admin-title">Admin Lookup</h3>

          <form method="GET">
            <div className="silver-trinkets__form-row">
              <input
                type="text"
                name="username"
                placeholder="Enter username"
                defaultValue={username}
                required
                className="silver-trinkets__input"
              />
              <button
                type="submit"
                className="silver-trinkets__submit-btn"
              >
                Lookup
              </button>
            </div>
          </form>

          {lookup.error && (
            <div className="silver-trinkets__error-box">
              <em>{lookup.error}</em>
            </div>
          )}

          {lookupResult && (
            <div className="silver-trinkets__result-box">
              <LinkNode
                title={lookupResult.username}
                type="user"
              />'s sanctity: {lookupResult.sanctity}
            </div>
          )}
        </div>
      )}
    </div>
  )
}

export default SilverTrinkets
