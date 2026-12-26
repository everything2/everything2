import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import SilverTrinkets from './SilverTrinkets'

afterEach(() => { delete global.fetch; openAt() })

// The page gets the shared user object, which says `admin`, not `is_admin` (#4874)
const member = { node_id: 2, title: 'member', admin: false }
const admin = { node_id: 1, title: 'root', admin: true }

const show = async (user, { sanctity = 3, lookup } = {}) => {
  const fetch = mockApi({ '/api/user/sanctity': (url) => (
    url.includes('username=') ? lookup : { success: 1, username: user.title, node_id: user.node_id, sanctity }
  ) })
  const view = render(<SilverTrinkets user={user} />)
  await screen.findByText(/You are not feeling|You feel/)
  return { ...view, asked: () => fetch.mock.calls.map(([url]) => url) }
}

describe('SilverTrinkets', () => {
  it.each([
    [0, 'You are not feeling very special right now.'],
    [7, 'You feel validated -- every day, your fellow users look upon you and approve -- you have collected 7 of their Silver Trinkets'],
  ])('says what %i trinkets feel like', async (sanctity, text) => {
    const { container } = await show(member, { sanctity })
    expect(container.querySelector('.silver-trinkets__message').textContent).toBe(text)
  })

  it("shows a member only their own, whatever the address says", async () => {
    openAt('?username=root')
    const { asked } = await show(member)
    expect(asked()).toEqual(['/api/user/sanctity'])
    expect(screen.queryByText('Admin Lookup')).toBeNull()
  })

  it('looks up the member in the address, beside your own', async () => {
    openAt('?username=genericeditor')
    const { asked, container } = await show(admin, { lookup: { success: 1, username: 'genericeditor', node_id: 5, sanctity: 7 } })
    expect(await screen.findByText(/'s sanctity: 7/)).toBeInTheDocument()
    expect(asked()).toContain('/api/user/sanctity?username=genericeditor')
    expect(container.querySelector('.silver-trinkets__message').textContent).toContain('collected 3 of')
    const box = screen.getByPlaceholderText('Enter username')
    expect(box).toHaveValue('genericeditor')
    expect(box).toHaveAttribute('name', 'username')
    expect(box.form.method).toBe('get')
  })

  it('shows the error from a success: 0 answer', async () => {
    openAt('?username=nobody')
    await show(admin, { lookup: { success: 0, state: 'no_such_user', error: "User 'nobody' not found" } })
    expect(await screen.findByText("User 'nobody' not found")).toBeInTheDocument()
    expect(screen.queryByText(/'s sanctity:/)).toBeNull()
  })
})
