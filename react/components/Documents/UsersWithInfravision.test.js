import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import UsersWithInfravision from './UsersWithInfravision'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/admin/users/infravision': answer }); return render(<UsersWithInfravision />) }

describe('UsersWithInfravision', () => {
  it.each([
    [['alice'], '1 user currently has infravision enabled.'],
    [['alice', 'bob'], '2 users currently have infravision enabled.'],
    [[], '0 users currently have infravision enabled.'],
  ])('counts and lists %j', async (names, text) => {
    const { container } = show({ success: 1, users: names.map((title, i) => ({ user_id: i + 5, title, level: 1, gp: 0 })) })
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect([...container.querySelectorAll('tbody a')].map((a) => a.textContent)).toEqual(names)
  })

  it('shows a refusal', async () => {
    const { container } = show({ success: 0, error: 'This page is restricted to administrators.' })
    await screen.findByText('This page is restricted to administrators.')
    expect(container.querySelector('.error-message')).not.toBeNull()
  })
})
