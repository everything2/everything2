import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import RecalculatedUsers from './RecalculatedUsers'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/xp/recalculated': answer }); return render(<RecalculatedUsers />) }

describe('RecalculatedUsers', () => {
  it('lists who has, with their level and XP', async () => {
    const { container } = show({ success: 1, users: [
      { node_id: 5, title: 'alice b', level: 3, xp: 12345 }, { node_id: 6, title: 'bob', level: 0, xp: 0 }
    ] })
    expect(await screen.findByText('alice b')).toHaveAttribute('href', '/user/alice%20b')
    expect(container.textContent).toContain('2 users found')
    expect(container.textContent).toContain('- Level: 3 - XP: 12,345')
  })

  it('says when nobody has', async () => {
    show({ success: 1, users: [] })
    expect(await screen.findByText('No users have run the Recalculate XP function yet.')).toBeInTheDocument()
    expect(screen.getByText('0 users found')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Editors only' })
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })
})
