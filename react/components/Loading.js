import React from 'react'

/**
 * What a page or a panel shows until its data arrives. A screen reader says it, too.
 *
 *   if (!data) return <Loading />
 *   {loading && <Loading what="polls" className="poll-directory__loading" />}
 */
const Loading = ({ what, className, as: Element = 'p' }) => (
  <Element role="status" className={className ? `loading ${className}` : 'loading'}>
    {what ? `Loading ${what}...` : 'Loading...'}
  </Element>
)

export default Loading
