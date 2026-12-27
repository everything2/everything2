import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import ShowUserVars from './ShowUserVars'

afterEach(() => { delete global.fetch; openAt() })

const answer = {
  success: 1, inspect_user: { node_id: 113, title: 'root' },
  vars_data: [{ key: 'easter_eggs', value: '5' }], user_data: [{ key: 'karma', value: '3' }]
}

describe('ShowUserVars', () => {
  it('shows an admin the member in ?username=, with a form to look up another', async () => {
    openAt('?username=root')
    const fetch = mockApi({ '/api/show_user_vars': answer })
    const { container } = render(<ShowUserVars data={{ type: 'show_user_vars' }} user={{ admin: true }} />)
    expect(await screen.findByText('easter_eggs')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/show_user_vars?username=root')
    const input = container.querySelector('input[name="username"]')
    expect(input.value).toBe('root')
    fireEvent.change(input, { target: { value: '' } })
    expect(input.value).toBe('')
  })

  it.each([[{ admin: false }], [undefined]])('has no lookup form for %j (#4390)', async (user) => {
    mockApi({ '/api/show_user_vars': answer })
    const { container } = render(<ShowUserVars data={{ type: 'show_user_vars' }} user={user} />)
    expect(await screen.findByText('easter_eggs')).toBeInTheDocument()
    expect(container.querySelector('input[name="username"]')).toBeNull()
    expect(container.textContent).not.toContain('Show User Vars') // the page header has the title (#4743)
  })

  it('shows the refusal', async () => {
    mockApi({ '/api/show_user_vars': { success: 0, error: 'Ummmm... no.' } })
    render(<ShowUserVars data={{ type: 'show_user_vars' }} user={{}} />)
    expect(await screen.findByText('Ummmm... no.')).toBeInTheDocument()
  })

  it('is only ever your own as Viewvars, with no lookup form', async () => {
    openAt('?username=someone')
    const fetch = mockApi({ '/api/show_user_vars': answer })
    const { container } = render(<ShowUserVars data={{ type: 'show_user_vars', viewvars_mode: 1 }} user={{ admin: true }} />)
    expect(await screen.findByText('easter_eggs')).toBeInTheDocument()
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/show_user_vars'])
    expect(container.querySelector('p').textContent).toBe('Showing variables for: root')
    expect(container.querySelector('input')).toBeNull()
  })
})
