import React from 'react'
import { render, screen } from '@testing-library/react'
import '@testing-library/jest-dom'
import ChatAuthor from './ChatAuthor'

describe('ChatAuthor', () => {
  it("shows the sender's name, linking to them", () => {
    render(<ChatAuthor author={{ node_id: 5, title: 'alice', type: 'user' }} />)
    expect(screen.getByRole('link', { name: 'alice' })).toHaveAttribute('href', '/user/alice')
  })

  it('shows their costume instead, still linking to them (#4673)', () => {
    render(<ChatAuthor author={{ node_id: 5, title: 'alice', type: 'user', costume: 'Spooky Ghost' }} />)
    expect(screen.getByRole('link', { name: 'Spooky Ghost' })).toHaveAttribute('href', '/user/alice')
    expect(screen.queryByText('alice')).not.toBeInTheDocument()
  })
})
