import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import GpOptouts from './GpOptouts'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/admin/users/gp_optouts': answer }); return render(<GpOptouts />) }

describe('GpOptouts', () => {
  it('lists who has, with their level and GP', async () => {
    show({ success: 1, users: [{ user_id: 5, title: 'alice', level: 3, gp: 40 }] })
    const item = (await screen.findByText('alice')).closest('li')
    expect(item.textContent).toBe('alice - Level: 3; GP: 40')
  })

  it('says when nobody has', async () => {
    show({ success: 1, users: [] })
    expect(await screen.findByText('No users have opted out of the GP system.')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    const { container } = show({ success: 0, error: 'This page is restricted to administrators.' })
    await screen.findByText('This page is restricted to administrators.')
    expect(container.querySelector('.gp-optouts__error')).not.toBeNull()
  })
})
