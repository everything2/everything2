import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import PitOfAbomination from './PitOfAbomination'

afterEach(() => { delete global.fetch })

const blocked = { node_id: 9, title: 'pest', type: 'user', hide_writeups: 1, block_messages: 0 }
const show = (answer) => {
  const fetch = mockApi({ '/api/userinteractions/': answer })
  return { fetch, ...render(<PitOfAbomination user={{ node_id: 2, title: 'me' }} />) }
}

describe('PitOfAbomination', () => {
  it('lists who you have blocked', async () => {
    const { fetch } = show({ success: 1, blocked_users: [blocked] })
    expect(await screen.findByText('pest')).toBeInTheDocument()
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/userinteractions/'])
  })

  it('shows its preamble while the list loads', () => {
    global.fetch = jest.fn(() => new Promise(() => {}))
    const { container } = render(<PitOfAbomination user={{}} />)
    expect(container.textContent).toContain('For they are an Offense in thine Eyes')
    expect(screen.getByText('Loading...')).toBeInTheDocument()
  })

  it('shows a failure', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
