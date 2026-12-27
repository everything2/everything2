import React from 'react'
import { showPage } from '../../test-utils'
import DatabaseLagOMeter from './DatabaseLagOMeter'

describe('DatabaseLagOMeter', () => {
  it('shows the uptime and the counts, with commas', async () => {
    const { container } = await showPage(<DatabaseLagOMeter />, '/api/database_lag_o_meter', {
      success: 1, uptime: '12+03:04:05', queries: 123456789, slow_queries: 4321, slow_query_threshold: '2.000000', slow_per_million: 35,
    })
    expect([...container.querySelectorAll('.database-lag-meter__stat-line')].map((p) => p.textContent)).toEqual([
      'Uptime: 12+03:04:05', 'Queries: 123,456,789', 'Slow (>2.000000 sec): 4,321', 'Slow/Million: 35',
    ])
  })
})
