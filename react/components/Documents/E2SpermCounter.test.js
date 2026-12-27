import React from 'react'
import { showPage } from '../../test-utils'
import E2SpermCounter from './E2SpermCounter'

describe('E2SpermCounter', () => {
  it('shows both numbers with commas', async () => {
    const { container } = await showPage(<E2SpermCounter />, '/api/e2_sperm_counter', { success: 1, total_sperm: 1700000000000123, online_sperm: 0 })
    expect([...container.querySelectorAll('.sperm-counter__number')].map((p) => p.textContent)).toEqual(['1,700,000,000,000,123', '0'])
  })
})
