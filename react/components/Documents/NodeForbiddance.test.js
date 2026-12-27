import React from 'react'
import { render, fireEvent } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import NodeForbiddance from './NodeForbiddance'

const victim = { user_id: 7, user_title: 'victim', forbidder_id: 9, forbidder_title: 'forbidder', reason: '' }

describe('NodeForbiddance', () => {
  afterEach(() => { delete global.fetch })

  // later: who is forbidden when the list is asked for again
  const show = async (forbidden_users = [victim], answer = { success: 1 }, later = forbidden_users) => {
    const lists = [forbidden_users, later]
    const fetch = mockApi({
      '/api/nodeforbiddance': () => ({ success: 1, forbidden_users: lists.shift() }),
      '/api/nodeforbiddance/forbid': answer,
      '/api/nodeforbiddance/unforbid': answer
    })
    const view = render(<NodeForbiddance />)
    await view.findByText('Currently Forbidden Users')
    return { ...view, posts: () => fetch.mock.calls.filter(([, { method }]) => method === 'POST').map(([url, { body }]) => [url, JSON.parse(body)]) }
  }

  it('lists who is forbidden, by whom and why, with the links in the reason', async () => {
    const { container } = await show([victim, { ...victim, user_id: 8, user_title: 'other', reason: 'see <a href="/title/spam">spam</a>' }])
    const items = [...container.querySelectorAll('li')]
    expect(items.map((li) => li.textContent)).toEqual([
      'victim is forbidden by forbidder (No reason given) unforbid', 'other is forbidden by forbidder (see spam) unforbid'])
    expect(items[1].querySelector('small a')).toHaveAttribute('href', '/title/spam')
  })

  it('says when nobody is', async () => {
    const { getByText } = await show([])
    expect(getByText('No users are currently forbidden.')).toBeInTheDocument()
  })

  it('shows a refusal instead of the form', async () => {
    mockApi({ '/api/nodeforbiddance': { success: 0, error: 'Admin access required' } })
    const { findByText, queryByRole } = render(<NodeForbiddance />)
    expect(await findByText('Admin access required')).toBeInTheDocument()
    expect(queryByRole('button')).toBeNull()
  })

  // Forbid and unforbid are API calls, then the list is asked for again (#4408)
  it('forbids, shows the new list and clears the form', async () => {
    const { getByPlaceholderText, getByRole, findByText, posts } = await show([victim], undefined, [victim, { ...victim, user_id: 8, user_title: 'baduser' }])
    fireEvent.change(getByPlaceholderText('Username'), { target: { value: 'baduser' } })
    fireEvent.change(getByPlaceholderText('Reason for forbiddance'), { target: { value: 'spamming' } })
    fireEvent.click(getByRole('button', { name: /forbid user/i }))
    expect(await findByText('baduser')).toBeInTheDocument()
    expect(getByPlaceholderText('Username')).toHaveValue('')
    expect(getByPlaceholderText('Reason for forbiddance')).toHaveValue('')
    expect(posts()).toEqual([['/api/nodeforbiddance/forbid', { user: 'baduser', reason: 'spamming' }]])
  })

  it('unforbids, and shows the new list', async () => {
    const { getByRole, findByText, posts } = await show([victim], undefined, [])
    fireEvent.click(getByRole('button', { name: /unforbid/i }))
    expect(await findByText('No users are currently forbidden.')).toBeInTheDocument()
    expect(posts()).toEqual([['/api/nodeforbiddance/unforbid', { user_id: 7 }]])
  })

  it('shows an error and keeps the form when the API rejects', async () => {
    const { getByPlaceholderText, getByRole, findByText } = await show([victim], { success: 0, error: 'User not found: x' })
    fireEvent.change(getByPlaceholderText('Username'), { target: { value: 'x' } })
    fireEvent.click(getByRole('button', { name: /forbid user/i }))
    expect(await findByText('User not found: x')).toBeInTheDocument()
    expect(getByPlaceholderText('Username')).toHaveValue('x')
  })

  it('requires a username before forbidding (no request)', async () => {
    const { getByRole, getByText, posts } = await show()
    fireEvent.click(getByRole('button', { name: /forbid user/i }))
    expect(getByText(/enter a username/i)).toBeInTheDocument()
    expect(posts()).toEqual([])
  })
})
