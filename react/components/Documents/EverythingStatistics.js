import React from 'react'
import LinkNode from '../LinkNode'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * EverythingStatistics - Site-wide statistics display
 * Styles in CSS: .everything-statistics__*
 *
 * Fetch-driven (#4546): the Page is a pure gate; this fetches GET /api/everything_statistics.
 * Admin-only: the restricted-superdoc gate lives in the API, which returns
 * success:0/state:'permission' to non-admins.
 */
const EverythingStatistics = () => {
  const { data, error } = usePageData('/api/everything_statistics')

  const formatNumber = (num) => Number(num || 0).toLocaleString()

  if (error) {
    return <div className="everything-statistics"><p className="error-message" role="alert">{data?.state ? 'This page is restricted to administrators.' : error}</p></div>
  }

  if (!data) {
    return <div className="everything-statistics"><Loading /></div>
  }

  const {
    total_nodes,
    total_writeups,
    total_users,
    total_links,
    finger_node_id,
    news_node_id
  } = data

  return (
    <div className="everything-statistics">
      <p>Total Number of Nodes: {formatNumber(total_nodes)}</p>
      <p>Total Number of Writeups: {formatNumber(total_writeups)}</p>
      <p>Total Number of Users: {formatNumber(total_users)}</p>
      <p>Total Number of Links: {formatNumber(total_links)}</p>

      <p>
        You may also find the{' '}
        {finger_node_id ? (
          <LinkNode nodeId={finger_node_id} title="Everything Finger" />
        ) : (
          'Everything Finger'
        )}{' '}
        interesting if you are looking to pull something useful out of all these nodes. Useful? Ha.
      </p>

      {!!news_node_id && (
        <p>
          <LinkNode nodeId={news_node_id} title="news for noders. stuff that matters." />
        </p>
      )}
    </div>
  )
}

export default EverythingStatistics
