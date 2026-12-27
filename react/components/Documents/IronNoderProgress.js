import React from 'react'
import IronNoderStats from './IronNoderStats'
import { usePageData } from '../../hooks/usePageData'

/**
 * IronNoderProgress - this year's Iron Noder challenge, shown by IronNoderStats
 */
const IronNoderProgress = () => {
  const { data, error } = usePageData('/api/historical_iron_noder_stats/current')

  if (!data && !error) return <div className="iron-noder"><p>Loading...</p></div>
  return <IronNoderStats data={{ ...data, error }} />
}

export default IronNoderProgress
