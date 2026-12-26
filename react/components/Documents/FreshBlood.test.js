import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import FreshBlood from './FreshBlood'

afterEach(() => { delete global.fetch; openAt() })

const week = (over = {}) => ({
  success: 1, total_users: 120, logged_in_count: 70, locked_count: 2, start: 50, page_size: 50,
  users: [
    { user_id: 5, title: 'alice', nick: 'alice', createtime: '2026-12-26 07:15:17', lasttime: '2026-12-26 07:20:00', notetext: 'says hello' },
    { user_id: 6, title: 'bob', nick: 'bob', createtime: '2026-12-26 07:15:16', lasttime: null, notetext: '' }
  ],
  ...over
})

describe('FreshBlood', () => {
  it('shows the page in ?start= and links to those around it', async () => {
    openAt('?start=50')
    const fetch = mockApi({ '/api/new_users': week() })
    const { container } = render(<FreshBlood />)
    expect(await screen.findByText('alice')).toHaveAttribute('href', expect.stringContaining('alice'))
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/new_users?start=50'])
    expect(container.querySelector('p').textContent).toBe('In the past week, 120 users enrolled. Of those, 70 logged in.')
    expect(screen.getByText('says hello')).toBeInTheDocument()
    const pager = container.querySelector('.fresh-blood__pagination')
    expect([...pager.querySelectorAll('a')].map((a) => a.getAttribute('href')))
      .toEqual([0, 0, 100, 100].map((start) => `/title/Page?start=${start}`))
  })

  it("says when someone last logged in, or that they never did", async () => {
    mockApi({ '/api/new_users': week() })
    render(<FreshBlood />)
    const lastSeen = async (name) => (await screen.findByText(name)).closest('tr').cells[2].textContent
    expect(await lastSeen('alice')).toMatch(/\d/)
    expect(await lastSeen('bob')).toBe('never')
  })

  it('says when nobody signed up', async () => {
    mockApi({ '/api/new_users': week({ total_users: 0, logged_in_count: 0, start: 0, users: [] }) })
    render(<FreshBlood />)
    expect(await screen.findByText('No new users this week')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/new_users': { success: 0, error: 'Editors only' } })
    render(<FreshBlood />)
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })
})
