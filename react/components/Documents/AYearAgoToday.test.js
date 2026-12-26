import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import AYearAgoToday from './AYearAgoToday'

afterEach(() => { delete global.fetch; openAt() })

// The page once it has loaded what the API answers
const show = async (answer) => {
  const fetch = mockApi({ '/api/a_year_ago_today': answer })
  const view = render(<AYearAgoToday />)
  await screen.findByText('Turn the clock back!')
  return { ...view, fetch }
}

describe('AYearAgoToday', () => {
  it('asks for the year and page in the address', async () => {
    openAt('?yearsago=3&startat=50')
    const { fetch } = await show({ success: 1, current_year: 2026, count: 0, yearsago: 3, startat: 50, nodes: [] })
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/a_year_ago_today?yearsago=3&startat=50'])
  })

  it('says when it could not load', async () => {
    mockApi({ '/api/a_year_ago_today': { success: 0, error: 'Not today' } })
    render(<AYearAgoToday />)
    expect(screen.getByText('Loading...')).toBeInTheDocument()
    expect(await screen.findByText('Not today')).toBeInTheDocument()
  })
})

// Rows in the shape Application::previous_years_entry emits (#4579)
describe('AYearAgoToday with writeup rows (#4579)', () => {
  const row = (over = {}) => ({
    node_id: 501,
    createtime: '2025-11-15T23:30:00Z', // late UTC: a local-time formatter would roll this to the 16th east of UTC
    parent: { node_id: 500, title: 'Iron Noder 2025' },
    author: { node_id: 113, title: 'root' },
    ...over,
  })
  const page = (over = {}) => ({ success: 1, current_year: 2026, count: 1, yearsago: 1, startat: 0, nodes: [row()], ...over })

  it('renders a row: parent title, author, and the date in UTC', async () => {
    await show(page())
    expect(screen.getByText('Iron Noder 2025')).toBeInTheDocument()
    expect(screen.getByText('root')).toBeInTheDocument()
    expect(screen.getByText(/entered on Nov 15, 2025/)).toBeInTheDocument()
  })

  it('says the first page is the start, with no earlier range to link to', async () => {
    await show(page({ count: 120 }))
    expect(screen.getByText('(start of list)')).toBeInTheDocument()
    expect(document.body.textContent).not.toMatch(/-50/)
  })

  it('tolerates a missing parent and author (server sends null)', async () => {
    await show(page({ nodes: [row({ parent: null, author: null })] }))
    expect(screen.getByText('(untitled)')).toBeInTheDocument()
    expect(screen.getByText(/by\s+unknown/)).toBeInTheDocument()
    expect(screen.queryByText('full')).toBeNull()
  })

  // Where a link actually goes once the browser resolves it (LinkNode's raw href keeps a literal space).
  const PAGE = '/title/A%20Year%20Ago%20Today'
  const dest = (a) => { const u = new URL(a.href); return u.origin + u.pathname + u.search }

  it('pagination does arithmetic, not string concatenation', async () => {
    const { container } = await show(page({ count: 200, startat: 50 }))
    const hrefs = [...container.querySelectorAll('.year-ago-today__pagination a')].map(dest)
    expect(hrefs).toContain(`http://localhost${PAGE}?yearsago=1&startat=100`) // was startat=5050 with string startat
    expect(hrefs).toContain(`http://localhost${PAGE}?yearsago=1`)             // prev to the first page drops startat=0
  })

  it('under prod\'s guest <base href>, year and page links still resolve to this page, not the homepage', async () => {
    // Prod emits this for guests; the old bare "?yearsago=2" hrefs resolved against it -> the homepage.
    const base = document.createElement('base')
    base.href = 'https://everything2.com'
    document.head.appendChild(base)
    try {
      const { container } = await show(page({ count: 200, startat: 50 }))
      const links = [...container.querySelectorAll('.year-ago-today__pagination a, .year-ago-today__years a')]
      expect(links.length).toBeGreaterThan(5)
      links.forEach((a) => {
        expect(a.getAttribute('href').startsWith('?')).toBe(false)
        expect(dest(a).startsWith(`https://everything2.com${PAGE}?yearsago=`)).toBe(true)
      })
      const y2024 = links.find((a) => a.textContent === '2024')
      expect(dest(y2024)).toBe(`https://everything2.com${PAGE}?yearsago=2`) // a year jump drops startat
    } finally {
      base.remove()
    }
  })

  it('wording and year highlight follow yearsago', async () => {
    const { unmount } = await show(page({ yearsago: 1 }))
    expect(screen.getByText(/writeups submitted a year ago today/)).toBeInTheDocument()
    unmount()
    const { container } = await show(page({ yearsago: 2 }))
    expect(screen.getByText(/writeups submitted 2 years ago today/)).toBeInTheDocument()
    expect(container.querySelector('.year-ago-today__years strong').textContent).toBe('2024')
  })
})
