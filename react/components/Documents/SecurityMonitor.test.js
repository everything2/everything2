import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import SecurityMonitor from './SecurityMonitor'

afterEach(() => { delete global.fetch; openAt() })

const categories = [
  { id: 5, name: 'Kill reasons', group: 'content', count: 120 },
  { id: 1, name: 'User Signup', group: 'accounts', count: 100 }
]
const opened = {
  success: 1, categories, viewing_type: 5, startat: 50, total: 120, page_size: 50,
  entries: [
    { subject_id: 999, subject_title: 'Some Node', user_id: 114, user_title: 'root', time: '2026-06-13 00:00:00', details: 'X removed Y' },
    { subject_id: 0, subject_title: null, user_id: 114, user_title: 'root', time: '2026-06-13 00:01:00', details: 'no subject here' }
  ]
}

describe('SecurityMonitor', () => {
  it('lists the categories, each linking to its events by id', async () => {
    openAt('?node_id=42')
    const fetch = mockApi({ '/api/security_monitor': { success: 1, categories } })
    const { container } = render(<SecurityMonitor />)
    expect(await screen.findByText('Kill reasons')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/security_monitor')
    expect(container.querySelector('a[href="/title/Page?node_id=42&sectype=5"]')).toBeTruthy()
    expect(container.querySelector('a[href*="startat"]')).toBeNull()
  })

  it('opens the category and page in the address, and pages both ways', async () => {
    openAt('?sectype=5&startat=50')
    const fetch = mockApi({ '/api/security_monitor': opened })
    const { container } = render(<SecurityMonitor />)
    expect(await screen.findByText('Some Node')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/security_monitor?sectype=5&startat=50')
    expect(screen.getByText('no subject here')).toBeInTheDocument() // an entry without a subject
    expect(container.querySelector('a[href="/title/Page?sectype=5&startat=0"]')).toBeTruthy()
    expect(container.querySelector('a[href="/title/Page?sectype=5&startat=100"]')).toBeTruthy()
    // another category starts from its first page
    expect(container.querySelector('a[href="/title/Page?sectype=1"]')).toBeTruthy()
  })

  it('has a Subject column only when an entry on the page has one', async () => {
    const cellsPerEntry = () => [...document.querySelectorAll('.security-monitor__log-table tbody tr')].map((row) => row.cells.length)
    openAt('?sectype=5&startat=50')
    mockApi({ '/api/security_monitor': opened })
    const { unmount } = render(<SecurityMonitor />)
    expect(await screen.findByRole('columnheader', { name: 'Subject' })).toBeInTheDocument()
    expect(cellsPerEntry()).toEqual([4, 4])
    unmount()

    mockApi({ '/api/security_monitor': { ...opened, entries: [opened.entries[1]] } })
    render(<SecurityMonitor />)
    expect(await screen.findByText('no subject here')).toBeInTheDocument()
    expect(screen.getAllByRole('columnheader').map((th) => th.textContent)).toEqual(['User', 'Time', 'Details'])
    expect(cellsPerEntry()).toEqual([3])
  })

  it('shows the refusal', async () => {
    mockApi({ '/api/security_monitor': { success: 0, error: 'This page is restricted to editors.' } })
    render(<SecurityMonitor />)
    expect(await screen.findByText('This page is restricted to editors.')).toBeInTheDocument()
  })
})
