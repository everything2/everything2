import React, { useState } from 'react'
import LinkNode from '../LinkNode'
import { urlParams, hrefWithParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Ip2name - Look up users by IP address.
 * Styles in CSS: .ip2name__*
 * Admin tool that searches user settings for matching IP addresses (?ipaddy=).
 */
const Ip2name = () => {
  const [searchedIp] = useState(() => urlParams().text('ipaddy'))
  const [ipaddy, setIpaddy] = useState(searchedIp)
  const { data, error } = usePageData(searchedIp ? '/api/ip2name' : null, { ipaddy: searchedIp })
  const results = data?.results || []

  if (error) {
    return (
      <div className="ip2name">
        <div className="ip2name__error-box">
          <p>{error}</p>
        </div>
      </div>
    )
  }

  const handleSubmit = (e) => {
    e.preventDefault()
    window.location.href = hrefWithParams({ ipaddy })
  }

  return (
    <div className="ip2name">
      <p className="ip2name__warning">
        Please use me sparingly! I am expensive to run! Note: this probably won&apos;t work too well
        with people that have dynamic IP addresses.
      </p>

      {searchedIp && !data && <Loading />}

      {data && (
        <div className="ip2name__results">
          {results.length > 0 ? (
            <>
              <p>
                <strong>Users found:</strong>
              </p>
              <ul className="ip2name__list">
                {results.map((user) => (
                  <li key={user.node_id}>
                    <LinkNode nodeId={user.node_id} title={user.title} />
                  </li>
                ))}
              </ul>
            </>
          ) : (
            <p>
              <em>nein!</em>
            </p>
          )}
        </div>
      )}

      <form onSubmit={handleSubmit} className="ip2name__form">
        <label>
          IP Address:{' '}
          <input
            type="text"
            value={ipaddy}
            onChange={(e) => setIpaddy(e.target.value)}
            className="ip2name__input"
            placeholder="e.g. 192.168.1.1"
          />
        </label>{' '}
        <button type="submit" className="ip2name__button">
          Search
        </button>
      </form>
    </div>
  )
}

export default Ip2name
