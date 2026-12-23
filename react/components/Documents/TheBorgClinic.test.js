import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TheBorgClinic from './TheBorgClinic'

afterEach(() => { delete global.fetch; openAt() })

const admin = { admin: true, title: 'root' }
const patient = { success: 1, user: 'victim', user_id: 779, borg_count: 0 }

describe('TheBorgClinic', () => {
  it('refuses anyone but admins, asking for nothing', () => {
    openAt('?clinic_user=victim')
    const fetch = mockApi()
    render(<TheBorgClinic user={{ editor: true }} />)
    expect(screen.getByText('This page is restricted to administrators.')).toBeInTheDocument()
    expect(fetch).not.toHaveBeenCalled()
  })

  it('starts with a lookup form holding your own name', () => {
    const fetch = mockApi()
    render(<TheBorgClinic user={admin} />)
    expect(screen.getByDisplayValue('root')).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: /do it/i })).toHaveLength(1)
    expect(fetch).not.toHaveBeenCalled()
  })

  it('looks a member up by going to their address', () => {
    const { container } = render(<TheBorgClinic user={admin} />)
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'someone else' } })
    fireEvent.submit(container.querySelector('form'))
    expect(window.location.href).toBe('/title/Page?clinic_user=someone+else')
  })

  it('opens the member in the address and saves a new count (#4449)', async () => {
    openAt('?clinic_user=victim')
    const fetch = mockApi({ '/api/borgclinic': patient, '/api/borgclinic/setborg': { success: 1, user: 'victim', borg_count: 42 } })
    const { container } = render(<TheBorgClinic user={admin} />)
    fireEvent.change(await screen.findByDisplayValue('0'), { target: { value: '42' } })
    expect(fetch.mock.calls[0][0]).toBe('/api/borgclinic?clinic_user=victim')
    // the lookup's own button stays, with no "another patient" link
    expect(screen.getAllByRole('button', { name: /do it/i })).toHaveLength(2)
    expect(screen.queryByText(/another patient/i)).toBeNull()

    window.location.href = ''
    fireEvent.submit(container.querySelector('.borg-clinic__user-section'))
    await waitFor(() => expect(window.location.href).toBe('/title/Page?clinic_user=victim'))
    expect(JSON.parse(fetch.mock.calls[1][1].body)).toEqual({ user: 'victim', count: '42' })
  })

  it('shows why a save failed', async () => {
    openAt('?clinic_user=victim')
    mockApi({ '/api/borgclinic': patient, '/api/borgclinic/setborg': { success: 0, error: 'nope' } })
    const { container } = render(<TheBorgClinic user={admin} />)
    await screen.findByDisplayValue('0')
    fireEvent.submit(container.querySelector('.borg-clinic__user-section'))
    expect(await screen.findByText('nope')).toBeInTheDocument()
  })
})
