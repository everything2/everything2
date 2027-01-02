import React from 'react'
import IronNoderStats from './IronNoderStats'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * IronNoderProgress - this year's Iron Noder challenge, shown by IronNoderStats
 */
const IronNoderProgress = () => {
  const { data, error } = usePageData('/api/historical_iron_noder_stats/current')

  if (!data && !error) return <div className="iron-noder"><Loading /></div>
  return <IronNoderStats data={{ ...data, error }} />
}

export default IronNoderProgress
