import React from 'react'
import usePageData from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Ipfrom - IP address lookup page
 *
 * Shows the user's IP address as detected by the server
 */
const Ipfrom = () => {
  const { data, error } = usePageData('/api/ipfrom')

  if (error) return <p className="error-message">{error}</p>
  if (!data) return <Loading />

  return (
    <div className="document">
      <p>
        Looks like you're coming from <strong>{data.ip || 'unknown'}</strong>
      </p>
      <p>Hope that helps.</p>
    </div>
  )
}

export default Ipfrom
