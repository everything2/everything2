import React from 'react'
import IronNoderStats from './IronNoderStats'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * HistoricalIronNoderStats - a past year's Iron Noder challenge (?year=), shown by IronNoderStats
 */
const HistoricalIronNoderStats = () => {
  const { data, error } = usePageData('/api/historical_iron_noder_stats', { year: urlParams().text('year') })

  if (!data && !error) return <div className="iron-noder"><Loading /></div>
  return <IronNoderStats data={{ ...data, error, is_historical: 1 }} />
}

export default HistoricalIronNoderStats
