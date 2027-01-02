import React from 'react'
import LinkNode from '../LinkNode'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Your Nodeshells - Shows nodeshells created by a user
 *
 * Nodeshells are e2nodes with no writeups. Yours, or those of the member in ?username=.
 */
const YourNodeshells = ({ user }) => {
  const { data, error } = usePageData('/api/nodeshells', { username: urlParams().text('username') })

  if (error) return <div className="document"><p>{error}</p></div>
  if (!data) return <div className="document"><Loading /></div>

  const { for_user, state, nodeshells } = data
  const isCurrentUser = for_user && user && for_user.node_id === user.node_id

  return (
    <div className="document">
      {state && (
        <p className="your-nodeshells__error">User not found</p>
      )}

      <p>
        {isCurrentUser ? 'Your' : (
          <>
            {for_user && <LinkNode nodeId={for_user.node_id} title={for_user.title} />}'s
          </>
        )} nodeshells:
      </p>

      {nodeshells.length === 0 ? (
        <p><em>No nodeshells found</em></p>
      ) : (
        <ol>
          {nodeshells.map((n) => (
            <li key={n.node_id}>
              <LinkNode nodeId={n.node_id} title={n.title} />
            </li>
          ))}
        </ol>
      )}
    </div>
  )
}

export default YourNodeshells
