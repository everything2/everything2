import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import RandomNodeshells from './RandomNodeshells'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/nodeshells/random': answer }); return render(<RandomNodeshells />) }

// Guests never reach this page: the server sends them to the login page (#4895).
describe('RandomNodeshells', () => {
  it('lists what it found and how it looked', async () => {
    const { container } = show({ success: 1, num_searched: 1200, nodeshells: [{ node_id: 40, title: 'an empty node' }, { node_id: 41, title: 'another' }] })
    expect(await screen.findByText('an empty node')).toHaveAttribute('href', '/?node_id=40')
    expect(container.textContent).toContain('The code picks 1200 random possible node_ids')
    expect(container.querySelector('.random-nodeshells__result-text').textContent).toBe('Here are 2 random nodeshells:')
  })

  it('finds nothing', async () => {
    const { container } = show({ success: 1, num_searched: 1200, nodeshells: [] })
    expect(await screen.findByText('How this works:')).toBeInTheDocument()
    expect(container.querySelector('.random-nodeshells__result-text').textContent).toBe('Here are 0 random nodeshells:')
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
