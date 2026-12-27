import React from 'react'
import { showPage } from '../../test-utils'
import BountyHuntersWanted from './BountyHuntersWanted'

const show = (bounties) => showPage(<BountyHuntersWanted />, '/api/bounties', { success: 1, bounties })
const rows = ({ container }) => [...container.querySelectorAll('tbody tr')].map((tr) => [...tr.children].map((td) => td.textContent))

describe('BountyHuntersWanted', () => {
  it('shows the five newest bounties, newest first', async () => {
    const bounties = [1, 2, 3, 4, 5, 6].map((n) => ({ number: n, requester: `sheriff ${n}`, outlaw: `[outlaw ${n}]`, reward: n === 6 ? 'N/A' : n * 10 }))
    const view = await show(bounties)
    expect(rows(view)).toEqual([
      ['sheriff 6', 'outlaw 6', 'N/A'], ['sheriff 5', 'outlaw 5', '50'], ['sheriff 4', 'outlaw 4', '40'],
      ['sheriff 3', 'outlaw 3', '30'], ['sheriff 2', 'outlaw 2', '20'],
    ])
    expect(view.container.querySelector('.bounty-hunters-wanted__footer a').getAttribute('href')).toContain("Everything")
  })
  it('says when there are none', async () => {
    expect(rows(await show([]))).toEqual([['No active bounties at this time.']])
  })
})
