import React, { useState, useEffect } from 'react'
import RegistryFooter from '../shared/RegistryFooter'
import { urlParams, pushParams, onUrlChange } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

const emptyFromUrl = () => urlParams().flag('include_empty')

/**
 * TheRegistries - List all registries by most recent entry
 * Styles in CSS: .the-registries__*
 *
 * Fetch-driven (#4548): the Page is a pure gate; this fetches GET /api/the_registries. The
 * "include empty" toggle refetches in place and pushes the URL (no full-page reload, was a
 * window.location assignment). Members only: the server sends guests to the login page.
 */
const TheRegistries = () => {
  const [showEmpty, setShowEmpty] = useState(emptyFromUrl)
  const { data, error } = usePageData('/api/the_registries', { include_empty: showEmpty })

  useEffect(() => onUrlChange(() => setShowEmpty(emptyFromUrl())), [])

  if (error) {
    return <div className="the-registries"><p className="error-message" role="alert">{error}</p></div>
  }

  if (!data) {
    return <div className="the-registries"><Loading /></div>
  }

  const { registries = [], count } = data

  return (
    <div className="the-registries">
      <p className="the-registries__intro">
        Registries are listed in order of most recent entry.
      </p>

      <div className="the-registries__toggle-container">
        <label className="the-registries__toggle-label">
          <input
            type="checkbox"
            checked={showEmpty}
            onChange={() => { pushParams({ include_empty: !showEmpty }); setShowEmpty(!showEmpty) }}
            className="the-registries__toggle-input"
          />
          <span className="the-registries__toggle-text">Include empty registries</span>
        </label>
      </div>

      {count === 0 ? (
        <div className="the-registries__empty-state">
          <p>No registries found.</p>
        </div>
      ) : (
        <ul className="the-registries__list">
          {registries.map((registry) => (
            <li key={registry.node_id} className="the-registries__list-item">
              <a href={`/?node_id=${registry.node_id}`} className="the-registries__link">
                {registry.title}
              </a>
              {registry.entry_count === 0 && (
                <span className="the-registries__empty-badge">(empty)</span>
              )}
            </li>
          ))}
        </ul>
      )}

      <RegistryFooter currentPage="the_registries" />
    </div>
  )
}

export default TheRegistries
