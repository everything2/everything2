import React, { useState } from 'react'
import LinkNode from '../LinkNode'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'

/**
 * ShowUserVars - Displays user variables for debugging.
 * Styles in CSS: .show-user-vars__*
 * Admin/Developer tool. Viewvars comes with its data; Show User Vars asks for the
 * member in ?username= (admins only, otherwise the viewer).
 */
const ShowUserVars = ({ data: pageData, user }) => {
  const viewvars_mode = pageData?.viewvars_mode
  const needsData = !viewvars_mode && !pageData?.access_denied
  const loaded = usePageData(needsData ? '/api/show_user_vars' : null, { username: urlParams().text('username') })
  const { inspect_user, vars_data = [], user_data = [] } = (needsData ? loaded.data : pageData) || {}
  const message = needsData ? loaded.error : pageData.access_denied && pageData.message
  const isAdmin = !!user?.admin

  const [typedName, setUsername] = useState(null)
  const username = typedName ?? inspect_user?.title ?? ''

  if (message) {
    return (
      <div className="show-user-vars">
        <div className="show-user-vars__error-box">
          <p>{message}</p>
        </div>
      </div>
    )
  }
  if (!inspect_user) {
    return <div className="show-user-vars"><p>Loading...</p></div>
  }

  const nodeId = window.e2?.node_id || ''

  return (
    <div className="show-user-vars">
      {viewvars_mode ? (
        <p>
          Showing variables for: <LinkNode nodeId={inspect_user.node_id} title={inspect_user.title} />
        </p>
      ) : isAdmin ? (
        <form method="GET" className="show-user-vars__form">
          <input type="hidden" name="node_id" value={nodeId} />
          <label>
            Showing user variables for{' '}
            <input
              type="text"
              name="username"
              value={username}
              onChange={(e) => setUsername(e.target.value)}
              className="show-user-vars__input"
              size={30}
            />
          </label>{' '}
          <button type="submit" className="show-user-vars__button">
            Show user vars
          </button>
        </form>
      ) : (
        <p>
          <LinkNode nodeId={inspect_user.node_id} title={inspect_user.title} />
        </p>
      )}

      {/* VARS table */}
      <h3 className="show-user-vars__subtitle">VARS</h3>
      <table className="show-user-vars__table">
        <tbody>
          {vars_data.map((item, idx) => (
            <tr key={item.key} className={idx % 2 === 1 ? 'show-user-vars__row--even' : 'show-user-vars__row--odd'}>
              <td className="show-user-vars__key-cell">{item.key}</td>
              <td className="show-user-vars__value-cell">{String(item.value)}</td>
            </tr>
          ))}
        </tbody>
      </table>

      {/* USER table (admin only) */}
      {isAdmin && user_data.length > 0 && (
        <>
          <h3 className="show-user-vars__subtitle">USER</h3>
          <table className="show-user-vars__table">
            <tbody>
              {user_data.map((item, idx) => (
                <tr key={item.key} className={idx % 2 === 1 ? 'show-user-vars__row--even' : 'show-user-vars__row--odd'}>
                  <td className="show-user-vars__key-cell">{item.key}</td>
                  <td className="show-user-vars__value-cell">{String(item.value)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </>
      )}
    </div>
  )
}

export default ShowUserVars
