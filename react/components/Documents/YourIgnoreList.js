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
 * Your Ignore List - Shows who you're ignoring and who's ignoring you
 *
 * Admins and chanops can check other users' ignore lists (?username=)
 */
const YourIgnoreList = ({ user }) => {
  const username = urlParams().text('username')
  const { data, error } = usePageData('/api/messageignores/lists', { username })

  if (error) return <div className="document"><p>{error}</p></div>
  if (!data) return <div className="document"><Loading /></div>

  const { for_user, ignoring_messages_from, messages_ignored_by } = data
  const state = username ? data.state : 'no_username'
  const isCurrentUser = for_user && user && for_user.node_id === user.node_id
  const canCheckOthers = Boolean(user && (user.admin || user.chanop))

  return (
    <div className="document">
      {canCheckOthers && (
        <div className="ignore-list__check-form">
          <p>Check on user: {/* TODO: Add username_selector component */}
            {state && <em className="ignore-list__error">{STATE_COPY[state]}</em>}
          </p>
        </div>
      )}

      <p>
        {isCurrentUser ? 'You are ignoring' : (
          <>
            {for_user && <LinkNode nodeId={for_user.node_id} title={for_user.title} />} is ignoring
          </>
        )}:
      </p>

      {ignoring_messages_from.length === 0 ? (
        <em>no one</em>
      ) : (
        <ol>
          {ignoring_messages_from.map((n) => (
            <li key={n.node_id}>
              <LinkNode nodeId={n.node_id} title={n.title} />
            </li>
          ))}
        </ol>
      )}

      <p>
        {isCurrentUser ? 'You are being ignored by' : (
          <>
            {for_user && <LinkNode nodeId={for_user.node_id} title={for_user.title} />} is ignored by
          </>
        )}:
      </p>

      {messages_ignored_by.length === 0 ? (
        <em>no one</em>
      ) : (
        <ol>
          {messages_ignored_by.map((n) => (
            <li key={n.node_id}>
              <LinkNode nodeId={n.node_id} title={n.title} />
            </li>
          ))}
        </ol>
      )}

      <p>
        <small>
          You can ignore people more thoroughly at the <LinkNode title="Pit of Abomination" />
        </small>
      </p>
    </div>
  )
}

export default YourIgnoreList
