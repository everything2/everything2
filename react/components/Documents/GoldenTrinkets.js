import React from 'react'
import LinkNode from '../LinkNode'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

const STATE_COPY = {
  no_such_user: 'User not found',
  no_username: 'No other given'
}

/**
 * Golden Trinkets - Display user's karma (blessings received)
 * Styles in CSS: .golden-trinkets__*
 *
 * Shows your own karma; admins can look someone else's up (?username=).
 */
const GoldenTrinkets = ({ user }) => {
  const isAdmin = !!user?.admin
  const username = isAdmin ? urlParams().text('username') : ''
  const own = usePageData('/api/user/karma')
  const lookup = usePageData(username ? '/api/user/karma' : null, { username })

  if (own.error) return <div className="golden-trinkets"><p>{own.error}</p></div>
  if (!own.data) return <div className="golden-trinkets"><Loading /></div>

  const karma = own.data.karma
  const forUser = lookup.data?.success ? lookup.data : null
  const error = username ? STATE_COPY[lookup.data?.state] || lookup.error : STATE_COPY.no_username

  return (
    <div className="golden-trinkets">
      <div className="golden-trinkets__message">
        {karma === 0 ? (
          <em>You are not feeling very special.</em>
        ) : karma < 0 ? (
          <strong>You feel a burning sensation...</strong>
        ) : (
          <>
            You feel blessed -- every day, the gods see you and are glad -- you have collected {karma} of
            their <LinkNode title="bless" type="document" display="Golden Trinkets" />
          </>
        )}
      </div>

      {isAdmin && (
        <div className="golden-trinkets__admin-box">
          <h3 className="golden-trinkets__admin-title">Admin Lookup</h3>

          <form method="GET">
            <div className="golden-trinkets__form-row">
              <input
                type="text"
                name="username"
                placeholder="Enter username"
                defaultValue=""
                className="golden-trinkets__input"
              />
              <button
                type="submit"
                className="golden-trinkets__submit-btn"
              >
                Lookup
              </button>
            </div>
          </form>

          {error && (
            <div className="golden-trinkets__error-box">
              <em>{error}</em>
            </div>
          )}

          {forUser && (
            <div className="golden-trinkets__result-box">
              <LinkNode title={forUser.username} type="user" />'s karma: {forUser.karma}
            </div>
          )}
        </div>
      )}
    </div>
  )
}

export default GoldenTrinkets
