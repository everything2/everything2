import React from 'react'
import { showPage } from '../../test-utils'
import IronNoderProgress from './IronNoderProgress'

const show = (answer) => showPage(<IronNoderProgress />, '/api/historical_iron_noder_stats/current', answer)

describe('IronNoderProgress', () => {
  it("shows this year's iron noders", async () => {
    const { container } = await show({
      success: 1, year: 2026, writeup_goal: 30, max_daylogs: 5, is_participant: 0, stats: { total_noders: 1, total_writeups: 1 },
      participants: [{ user: { node_id: 7, title: 'alice' }, writeup_count: 1, excess_daylogs: 0, is_iron: 0, writeups: [] }],
    })
    expect(container.querySelector('.iron-noder__header')).toHaveTextContent('Iron Noder Progress for 2026')
    expect(container.textContent).toContain('alice')
  })
  it('says when there is no list', async () => {
    const { container } = await show({ success: 0, year: 2026, error: 'Unable to find a list of iron noders.' })
    expect(container.querySelector('.iron-noder__error').textContent).toBe('Unable to find a list of iron noders.')
  })
})
