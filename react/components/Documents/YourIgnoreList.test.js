import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import YourIgnoreList from './YourIgnoreList'

afterEach(() => { delete global.fetch; openAt() })

const someone = (flags) => ({ node_id: 2, title: 'someone', ...flags })
const lists = (over = {}) => ({
  success: 1, for_user: { node_id: 2, title: 'someone' }, state: null,
  ignoring_messages_from: [{ node_id: 5, title: 'a pest' }], messages_ignored_by: [], ...over
})
const show = async (user, answer = lists(), search = '') => {
  openAt(search)
  const fetch = mockApi({ '/api/messageignores/lists': answer })
  const view = render(<YourIgnoreList user={user} />)
  await screen.findByText(/You can ignore people more thoroughly/)
  return { ...view, asked: () => fetch.mock.calls.map(([url]) => url) }
}
const checkOn = (container) => container.querySelector('.ignore-list__check-form')
const headings = (container) => [...container.querySelectorAll('.document > p')].slice(0, 2).map((p) => p.textContent)

describe('YourIgnoreList', () => {
  it('shows your own lists', async () => {
    const { container, asked } = await show(someone())
    expect(asked()).toEqual(['/api/messageignores/lists'])
    expect(headings(container)).toEqual(['You are ignoring:', 'You are being ignored by:'])
    expect(screen.getByText('a pest')).toBeInTheDocument()
    expect(screen.getByText('no one')).toBeInTheDocument()
    expect(checkOn(container)).toBeNull()
  })

  // The page gets the shared user object, which says `admin`/`chanop`, not `is_admin`/`is_chanop` (#4874)
  it.each(['admin', 'chanop'])('shows an %s someone else, from the address', async (flag) => {
    const { container, asked } = await show(someone({ [flag]: true }), lists({ for_user: { node_id: 9, title: 'root' } }), '?username=root')
    expect(asked()).toEqual(['/api/messageignores/lists?username=root'])
    expect(headings(container)).toEqual(['root is ignoring:', 'root is ignored by:'])
    expect(checkOn(container)).not.toBeNull()
    expect(container.querySelector('.ignore-list__error')).toBeNull()
  })

  // The API sends a code, the words live here (#4781)
  it.each([
    ['', null, 'No other given'],
    ['?username=nobody', 'no_such_user', 'User not found'],
  ])('tells an admin about the name in "%s"', async (search, state, text) => {
    const { container } = await show(someone({ admin: true }), lists({ state }), search)
    expect(container.querySelector('.ignore-list__error').textContent).toBe(text)
    expect(headings(container)[0]).toBe('You are ignoring:')
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/messageignores/lists': { success: 0, error: 'Login required' } })
    render(<YourIgnoreList user={someone()} />)
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
