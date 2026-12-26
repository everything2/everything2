import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import GoldenTrinkets from './GoldenTrinkets'

afterEach(() => { delete global.fetch; openAt() })

const member = { node_id: 123, title: 'testuser', admin: false }
const admin = { node_id: 113, title: 'root', admin: true }

// Your own karma without ?username=, and what the API says about anyone else
const show = async (user, { karma = 10, lookup } = {}) => {
  const fetch = mockApi({ '/api/user/karma': (url) => (
    url.includes('username=') ? lookup : { success: 1, username: user.title, node_id: user.node_id, karma }
  ) })
  const view = render(<GoldenTrinkets user={user} />)
  await screen.findByText(/You are not feeling|You feel/)
  return { ...view, asked: () => fetch.mock.calls.map(([url]) => url) }
}

describe('GoldenTrinkets', () => {
  it.each([
    [0, 'You are not feeling very special.'],
    [-5, 'You feel a burning sensation...'],
    [42, 'You feel blessed -- every day, the gods see you and are glad -- you have collected 42 of their Golden Trinkets'],
  ])('says what %i karma feels like', async (karma, text) => {
    const { container } = await show(member, { karma })
    expect(container.querySelector('.golden-trinkets__message').textContent).toBe(text)
  })

  it("shows a member only their own, whatever the address says", async () => {
    openAt('?username=root')
    const { asked } = await show(member)
    expect(asked()).toEqual(['/api/user/karma'])
    expect(screen.queryByText('Admin Lookup')).toBeNull()
  })

  it('offers an admin the lookup, as a form that puts the name in the address', async () => {
    const { asked } = await show(admin)
    expect(screen.getByText('Admin Lookup')).toBeInTheDocument()
    expect(screen.getByText('No other given')).toBeInTheDocument()
    const box = screen.getByPlaceholderText('Enter username')
    expect(box).toHaveAttribute('name', 'username')
    expect(box.form.method).toBe('get')
    expect(asked()).toEqual(['/api/user/karma'])
  })

  it('looks up the member in the address', async () => {
    openAt('?username=another%20user')
    const { asked, container } = await show(admin, { lookup: { success: 1, username: 'another user', node_id: 456, karma: 25 } })
    expect(await screen.findByText(/'s karma: 25/)).toBeInTheDocument()
    expect(asked()).toContain('/api/user/karma?username=another+user')
    expect(container.querySelector('.golden-trinkets__message').textContent).toContain('collected 10 of')
    expect(container.querySelector('.golden-trinkets__error-box')).toBeNull()
  })

  it('says when there is nobody by that name', async () => {
    openAt('?username=nobody')
    const { container } = await show(admin, { lookup: { success: 0, state: 'no_such_user', error: "User 'nobody' not found" } })
    expect(await screen.findByText('User not found')).toBeInTheDocument()
    expect(container.querySelector('.golden-trinkets__result-box')).toBeNull()
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/user/karma': { success: 0, error: 'Login required' } })
    render(<GoldenTrinkets user={member} />)
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
