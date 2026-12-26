import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import HistoricalIronNoderStats from './HistoricalIronNoderStats'

afterEach(() => { delete global.fetch; openAt() })

describe('HistoricalIronNoderStats', () => {
  it('shows the year in ?year=, with links to the others', async () => {
    openAt('?year=2019')
    const fetch = mockApi({ '/api/historical_iron_noder_stats': {
      success: 1, year: 2019, available_years: [2020, 2019], stats: {},
      participants: [{ user: { node_id: 5, title: 'alice' }, writeups: [], count: 0 }]
    } })
    const { container } = render(<HistoricalIronNoderStats />)
    expect(await screen.findByText('alice')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/historical_iron_noder_stats?year=2019')
    expect(container.textContent).toContain('Historical statistics for the Iron Noder challenge of November 2019.')
    expect(container.querySelector('a[href="/node/superdoc/Historical Iron Noder Stats?year=2020"]')).not.toBeNull()
  })

  it('says when a year has no group, and still offers the others', async () => {
    openAt('?year=1066')
    mockApi({ '/api/historical_iron_noder_stats': { success: 0, error: 'No group for 1066', available_years: [2020] } })
    const { container } = render(<HistoricalIronNoderStats />)
    expect(await screen.findByText('No group for 1066')).toBeInTheDocument()
    expect(container.querySelector('a[href="/node/superdoc/Historical Iron Noder Stats?year=2020"]')).not.toBeNull()
  })
})
