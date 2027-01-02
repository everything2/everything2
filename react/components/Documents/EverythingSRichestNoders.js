import React from 'react'
import LinkNode from '../LinkNode'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Everything's Richest Noders - Display GP wealth distribution
 * Styles in CSS: .richest-noders__*
 *
 * Fetch-driven (#4546): the Page is a pure gate; this fetches GET /api/everything_s_richest_noders.
 * Admin-only: the restricted-superdoc gate lives in the API, which returns
 * success:0/state:'permission' to non-admins.
 */
const EverythingSRichestNoders = () => {
  const { data, error } = usePageData('/api/everything_s_richest_noders')

  if (error) {
    return <div className="richest-noders"><p className="error-message" role="alert">{data?.state ? 'This page is restricted to administrators.' : error}</p></div>
  }

  if (!data) {
    return <div className="richest-noders"><Loading /></div>
  }

  const {
    total_gp = 0,
    richest_all = [],
    poorest = [],
    richest_top = [],
    top_percentage = 0,
    limit_all = 1500,
    limit_top = 10
  } = data

  return (
    <div className="richest-noders">
      {/* Top 1500 Richest Users */}
      <h3 className="richest-noders__heading">{limit_all} Richest Noders</h3>
      <ol className="richest-noders__list">
        {richest_all.map((user) => (
          <li key={user.user_id} className="richest-noders__list-item">
            <LinkNode id={user.user_id} display={user.title} /> ({user.gp}GP)
          </li>
        ))}
      </ol>

      <hr className="richest-noders__divider" />

      {/* 10 Poorest Users (excluding 0 GP) */}
      <h3 className="richest-noders__heading">{limit_top} Poorest Noders (ignore 0GP)</h3>
      <ol className="richest-noders__list">
        {poorest.map((user) => (
          <li key={user.user_id} className="richest-noders__list-item">
            <LinkNode id={user.user_id} display={user.title} /> ({user.gp}GP)
          </li>
        ))}
      </ol>

      <hr className="richest-noders__divider" />

      {/* Top 10 Richest Users */}
      <h3 className="richest-noders__heading">{limit_top} Richest Noders</h3>
      <ol className="richest-noders__list">
        {richest_top.map((user) => (
          <li key={user.user_id} className="richest-noders__list-item">
            <LinkNode id={user.user_id} display={user.title} /> ({user.gp}GP)
          </li>
        ))}
      </ol>

      {/* GP Statistics */}
      <p className="richest-noders__stats">
        <strong>Total GP in circulation:</strong> {Number(total_gp).toLocaleString()}
      </p>
      <p className="richest-noders__stats">
        The top {limit_top} users hold {Number(top_percentage).toFixed(2)}% of all the GP
      </p>
    </div>
  )
}

export default EverythingSRichestNoders
