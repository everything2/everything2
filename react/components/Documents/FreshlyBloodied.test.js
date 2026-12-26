import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import FreshlyBloodied from './FreshlyBloodied'

afterEach(() => { delete global.fetch; openAt() })

const week = (over = {}) => ({
  success: 1, total_users: 300, logged_in_count: 70, locked_count: 60, start: 50, page_size: 50,
  users: [{
    user_id: 5, title: 'spammer', nick: 'spammer', createtime: '2026-12-26 07:15:17', lasttime: '2026-12-26 07:20:00',
    notetext: 'link spam', validemail: 1, locker_id: 113, locker_name: 'root'
  }],
  ...over
})

describe('FreshlyBloodied', () => {
  it('shows the page of locked users in ?start=, with who locked them', async () => {
    openAt('?start=50')
    const fetch = mockApi({ '/api/new_users': week() })
    const { container } = render(<FreshlyBloodied />)
    const row = (await screen.findByText('spammer')).closest('tr')
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/new_users?locked=1&start=50'])
    expect(container.querySelector('p').textContent).toBe('In the past week, 300 users enrolled. Of those, 60 were locked.')
    expect(row.cells[2].textContent).toMatch(/\d/)
    expect([...row.cells].slice(3).map((cell) => cell.textContent)).toEqual(['link spam', 'root', 'Yes'])
    // 60 locked users make two pages, however many signed up
    const pager = container.querySelector('.freshly-bloodied__pagination')
    expect([...pager.querySelectorAll('a')].map((a) => a.getAttribute('href')))
      .toEqual(['/title/Page?start=0', '/title/Page?start=0'])
  })

  it('says when nobody was locked', async () => {
    mockApi({ '/api/new_users': week({ locked_count: 0, start: 0, users: [] }) })
    render(<FreshlyBloodied />)
    expect(await screen.findByText('No locked users this week')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/new_users': { success: 0, error: 'Editors only' } })
    render(<FreshlyBloodied />)
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })
})
