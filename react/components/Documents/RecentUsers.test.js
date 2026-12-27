import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import RecentUsers from './RecentUsers'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/recent_users': answer }); return render(<RecentUsers />) }

describe('RecentUsers', () => {
  it('lists who was here, with their staff symbols', async () => {
    const { container } = show({ success: 1, users: [
      { user_id: 5, username: 'alice', is_admin: 1, is_editor: 0, is_chanop: 1 },
      { user_id: 6, username: 'bob', is_admin: 0, is_editor: 0, is_chanop: 0 }
    ] })
    expect((await screen.findByText('alice')).closest('tr').cells[2].textContent).toBe('@+')
    expect(screen.getByText('bob').closest('tr').cells[2].textContent).toBe('')
    expect(container.querySelector('.recent-users__summary').textContent).toBe('2 users logged in within the last 24 hours')
  })

  it('says when nobody was', async () => {
    show({ success: 1, users: [] })
    expect(await screen.findByText('No users have logged in recently.')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Editors only' })
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })
})
