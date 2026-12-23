import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TheOracle from './TheOracle'

afterEach(() => { delete global.fetch; openAt() })

const page = { type: 'the_oracle', classic_mode: 0 }
const admin = { admin: true, editor: true }
const editor = { admin: false, editor: true }
const listing = { success: 1, username: 'someuser', user_id: 123, vars: [{ key: 'easter_eggs', value: '5' }] }

describe('TheOracle', () => {
  it.each([[page, {}, 'Access denied. This tool is restricted to Content Editors and administrators.'],
    [page, undefined, 'Access denied. This tool is restricted to Content Editors and administrators.'],
    [{ ...page, classic_mode: 1 }, editor, 'Access denied. The Oracle Classic is restricted to administrators.']])(
    'refuses those it is not for, asking for nothing', (data, user, message) => {
      openAt('?the_oracle_subject=someuser')
      const fetch = mockApi()
      render(<TheOracle data={data} user={user} />)
      expect(screen.getByText(message)).toBeInTheDocument()
      expect(fetch).not.toHaveBeenCalled()
    })

  it("lists a member's vars, with edit links for admins", async () => {
    openAt('?node_id=4&the_oracle_subject=someuser')
    const fetch = mockApi({ '/api/oracle/vars': listing })
    render(<TheOracle data={page} user={admin} />)
    expect((await screen.findByText('edit')).getAttribute('href')).toBe('/title/Page?node_id=4&userEdit=someuser&varEdit=easter_eggs')
    expect(fetch.mock.calls[0][0]).toBe('/api/oracle/vars?user=someuser')
    expect(screen.queryByText(/abbreviated list/)).toBeNull()
  })

  it('gives editors the short list and what it means, without edit links', async () => {
    openAt('?the_oracle_subject=someuser&userEdit=someuser&varEdit=easter_eggs')
    const fetch = mockApi({ '/api/oracle/vars': listing })
    const { container } = render(<TheOracle data={page} user={editor} />)
    expect(await screen.findByText('someuser')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/oracle/vars?user=someuser')
    expect(screen.getByText(/abbreviated list/)).toBeInTheDocument()
    expect(screen.getByText('how many easter eggs the noder has')).toBeInTheDocument()
    expect(container.querySelector('.oracle__table a[href*="varEdit"]')).toBeNull()
  })

  it('asks for the raw view on the Classic', async () => {
    openAt('?the_oracle_subject=someuser')
    const fetch = mockApi({ '/api/oracle/vars': listing })
    render(<TheOracle data={{ ...page, classic_mode: 1 }} user={admin} />)
    await screen.findByText('someuser')
    expect(fetch.mock.calls[0][0]).toBe('/api/oracle/vars?user=someuser&classic=1')
  })

  it('says when there is no such member', async () => {
    openAt('?the_oracle_subject=nobody')
    mockApi({ '/api/oracle/vars': { success: 0, error: 'User not found: nobody' } })
    render(<TheOracle data={page} user={admin} />)
    expect(await screen.findByText('User not found: nobody')).toBeInTheDocument()
  })
})

// #4405: saving a var is a POST, then a trip to the member's listing
describe('TheOracle editing', () => {
  const opened = { success: 1, username: 'someuser', var_name: 'easter_eggs', value: '5' }
  beforeEach(() => openAt('?node_id=4&userEdit=someuser&varEdit=easter_eggs'))

  it('opens the var, saves it and returns to the listing', async () => {
    const fetch = mockApi({ '/api/oracle/var': opened, '/api/oracle/setvar': { success: 1 } })
    render(<TheOracle data={page} user={admin} />)
    fireEvent.change(await screen.findByDisplayValue('5'), { target: { value: '9' } })
    expect(fetch.mock.calls[0][0]).toBe('/api/oracle/var?user=someuser&var=easter_eggs')
    fireEvent.click(screen.getByRole('button', { name: /save/i }))
    await waitFor(() => expect(window.location.href).toBe('/title/Page?node_id=4&the_oracle_subject=someuser'))
    expect(fetch.mock.calls[1][0]).toBe('/api/oracle/setvar')
    expect(JSON.parse(fetch.mock.calls[1][1].body)).toEqual({ user: 'someuser', var: 'easter_eggs', value: '9' })
  })

  it('stays put and says why when it is refused', async () => {
    mockApi({ '/api/oracle/var': opened, '/api/oracle/setvar': { success: 0, error: 'Admin access required' } })
    render(<TheOracle data={page} user={admin} />)
    const before = window.location.href
    fireEvent.click(await screen.findByRole('button', { name: /save/i }))
    expect(await screen.findByText('Admin access required')).toBeInTheDocument()
    expect(window.location.href).toBe(before)
  })
})
