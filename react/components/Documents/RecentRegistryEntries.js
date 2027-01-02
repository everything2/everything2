import React from 'react'
import RegistryFooter from '../shared/RegistryFooter'
import { renderE2Content } from '../Editor/E2HtmlSanitizer'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * RecentRegistryEntries - Show recent entries across all registries
 * Styles in CSS: .recent-registry-entries__*
 *
 * Fetch-driven (#4548): the Page is a pure gate; this fetches GET /api/recent_registry_entries.
 * Members only: the server sends guests to the login page.
 */
const RecentRegistryEntries = () => {
  const { data, error } = usePageData('/api/recent_registry_entries')

  if (error) {
    return <div className="recent-registry-entries"><p className="error-message" role="alert">{error}</p></div>
  }

  if (!data) {
    return <div className="recent-registry-entries"><Loading /></div>
  }

  const { entries = [] } = data

  return (
    <div className="recent-registry-entries">
      <p className="recent-registry-entries__intro">
        The most recent registry entries from across Everything2.
      </p>

      <table className="recent-registry-entries__table">
        <thead>
          <tr>
            <th className="recent-registry-entries__th">Registry</th>
            <th className="recent-registry-entries__th">User</th>
            <th className="recent-registry-entries__th">Data</th>
            <th className="recent-registry-entries__th">Comments</th>
            <th className="recent-registry-entries__th--center">Profile?</th>
          </tr>
        </thead>
        <tbody>
          {entries.length === 0 ? (
            <tr>
              <td colSpan="5" className="recent-registry-entries__empty-cell">
                <em>No registry entries found</em>
              </td>
            </tr>
          ) : (
            entries.map((entry, idx) => (
              <tr key={`${entry.registry.node_id}-${entry.user.node_id}`} className={idx % 2 === 1 ? 'recent-registry-entries__even-row' : 'recent-registry-entries__odd-row'}>
                <td className="recent-registry-entries__td">
                  <a href={`/?node_id=${entry.registry.node_id}`} className="recent-registry-entries__link">
                    {entry.registry.title}
                  </a>
                </td>
                <td className="recent-registry-entries__td">
                  <a href={`/?node_id=${entry.user.node_id}`} className="recent-registry-entries__link">
                    {entry.user.title}
                  </a>
                </td>
                <td className="recent-registry-entries__td" dangerouslySetInnerHTML={{ __html: entry.data ? renderE2Content(entry.data).html : '-' }} />
                <td className="recent-registry-entries__td" dangerouslySetInnerHTML={{ __html: entry.comments ? renderE2Content(entry.comments).html : '-' }} />
                <td className="recent-registry-entries__td--center">{entry.in_profile ? 'Yes' : 'No'}</td>
              </tr>
            ))
          )}
        </tbody>
      </table>

      <div className="recent-registry-entries__summary">
        Showing last 100 registry entries.
      </div>

      <RegistryFooter currentPage="recent" />
    </div>
  )
}

export default RecentRegistryEntries
