import React from 'react'
import LinkNode from '../LinkNode'
import TimeSince from '../TimeSince'
import { urlParams, hrefWithParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * FreshBlood - Display newly registered users from the past week
 *
 * Shows a paginated table of users who enrolled recently,
 * whether they've logged in, and any node notes.
 */
const FreshBlood = () => {
  const { data, error } = usePageData('/api/new_users', { start: urlParams().text('start') })

  if (error) {
    return <div className="error-message">{error}</div>
  }

  if (!data) {
    return <div className="fresh-blood"><Loading /></div>
  }

  const { total_users, logged_in_count, users, start, page_size } = data

  if (!total_users) {
    return <div className="info-message">No new users this week</div>
  }

  const totalPages = Math.ceil(total_users / page_size)
  const currentPage = Math.floor(start / page_size)

  // Generate page links
  const pageLinks = []
  for (let i = 0; i < totalPages; i++) {
    const pageStart = i * page_size
    const label = pageStart === 0 ? '1' : pageStart
    if (i === currentPage) {
      pageLinks.push(<strong key={i}>{label}</strong>)
    } else {
      pageLinks.push(
        <a key={i} href={hrefWithParams({ start: pageStart })}>{label}</a>
      )
    }
    pageLinks.push(' ')
  }

  const hasPrev = start > 0
  const hasNext = start + page_size < total_users

  return (
    <div className="fresh-blood">
      <p>
        In the past week, <strong>{total_users}</strong> users enrolled.
        Of those, <strong>{logged_in_count}</strong> logged in.
      </p>

      <div className="pagination fresh-blood__pagination">
        {hasPrev && (
          <>
            <a href={hrefWithParams({ start: start - page_size })}>&laquo; Later</a>
            {' '}
          </>
        )}
        {pageLinks}
        {hasNext && (
          <>
            <a href={hrefWithParams({ start: start + page_size })}>Earlier &raquo;</a>
          </>
        )}
      </div>

      <table className="fresh-blood__table">
        <thead>
          <tr>
            <th>Joined</th>
            <th>User</th>
            <th>Last logged in</th>
            <th>Node note</th>
          </tr>
        </thead>
        <tbody>
          {users.map((user, index) => (
            <tr key={user.user_id} className={index % 2 === 0 ? 'oddrow' : 'evenrow'}>
              <td>
                <TimeSince timestamp={user.createtime} />
              </td>
              <td>
                <LinkNode
                  node_id={user.user_id}
                  title={user.title}
                  type="user"
                />
              </td>
              <td>
                {user.lasttime ? (
                  <TimeSince timestamp={user.lasttime} />
                ) : (
                  'never'
                )}
              </td>
              <td>{user.notetext}</td>
            </tr>
          ))}
        </tbody>
      </table>

      <div className="pagination fresh-blood__pagination">
        {hasPrev && (
          <>
            <a href={hrefWithParams({ start: start - page_size })}>&laquo; Later</a>
            {' '}
          </>
        )}
        {pageLinks}
        {hasNext && (
          <>
            <a href={hrefWithParams({ start: start + page_size })}>Earlier &raquo;</a>
          </>
        )}
      </div>
    </div>
  )
}

export default FreshBlood
