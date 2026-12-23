import React, { useState, useEffect, useCallback } from 'react'
import RegistryFooter from '../shared/RegistryFooter'
import { urlParams, pushParams, onUrlChange } from '../../utils/urlParams'

/**
 * TheRegistries - List all registries by most recent entry
 * Styles in CSS: .the-registries__*
 *
 * Fetch-driven (#4548): the Page is a pure gate; this fetches GET /api/the_registries. The
 * "include empty" toggle refetches in place and pushes the URL (no full-page reload, was a
 * window.location assignment). Members only: the server sends guests to the login page.
 */
const TheRegistries = () => {
  const [data, setData] = useState(null)
  const [loading, setLoading] = useState(true)

  const load = useCallback((includeEmpty, { push } = {}) => {
    setLoading(true)
    const params = new URLSearchParams()
    if (includeEmpty) params.set('include_empty', '1')
    if (push) pushParams({ include_empty: Boolean(includeEmpty) })
    fetch(`/api/the_registries?${params}`, { credentials: 'same-origin' })
      .then((r) => r.json())
      .then((j) => setData(j))
      .catch(() => {})
      .finally(() => setLoading(false))
  }, [])

  useEffect(() => {
    const readEmpty = () => urlParams().flag('include_empty')
    load(readEmpty())
    return onUrlChange(() => load(readEmpty()))
  }, [load])

  if (loading && !data) {
    return <div className="the-registries"><p>Loading...</p></div>
  }

  const { registries = [], count, include_empty } = data || {}

  const showEmpty = Boolean(include_empty)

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
            onChange={() => load(!showEmpty, { push: true })}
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
