import React from 'react'
import LinkNode from '../LinkNode'

const STATE_COPY = {
  no_such_user: 'User not found',
  no_username: 'No other given'
}

/**
 * Your Ignore List - Shows who you're ignoring and who's ignoring you
 *
 * Staff/chanops can check other users' ignore lists
 */
const YourIgnoreList = ({ data, user }) => {
  const { for_user, error, ignoring_messages_from = [], messages_ignored_by = [] } = data
  const isCurrentUser = for_user && user && for_user.node_id === user.node_id
  const canCheckOthers = Boolean(user && (user.admin || user.chanop))

  return (
    <div className="document">
      {canCheckOthers && (
        <div className="ignore-list__check-form">
          <p>Check on user: {/* TODO: Add username_selector component */}
            {error && <em className="ignore-list__error">{STATE_COPY[error]}</em>}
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
