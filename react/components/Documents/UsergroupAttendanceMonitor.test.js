import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import UsergroupAttendanceMonitor from './UsergroupAttendanceMonitor'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/usergroup_attendance_monitor': answer }); return render(<UsergroupAttendanceMonitor />) }

describe('UsergroupAttendanceMonitor', () => {
  it('lists who has been away, their groups and the ones they ignore', async () => {
    const { container } = show({ success: 1, inactive_users: [{ user_id: 5, user_title: 'alice', groups: [
      { group_id: 11, group_title: 'edev', is_ignored: 0 }, { group_id: 12, group_title: 'gods', is_ignored: 1 }
    ] }] })
    const item = (await screen.findByText('alice')).closest('li')
    expect(item.textContent).toBe('alice (edev, gods-ignored)')
    expect(container.textContent).toContain('Total inactive users: 1')
  })

  it('says when nobody has', async () => {
    show({ success: 1, inactive_users: [] })
    expect(await screen.findByText('No inactive usergroup members found.')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    const { container } = show({ success: 0, error: 'This page is restricted to administrators.' })
    await screen.findByText('This page is restricted to administrators.')
    expect(container.textContent).toBe('This page is restricted to administrators.')
  })
})
