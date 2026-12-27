import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import IpBlacklist from './IpBlacklist'

// Interaction coverage (#4464): add/remove/paginate moved to POST /api/ip_blacklist/*,
// one unified interface. The `source` selects the audit event server-side.
describe('IpBlacklist interaction (#4464)', () => {
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  const baseData = {
    success: 1,
    entries: [{ id: 10, ip_address: '203.0.113.5', comment: 'spam', timestamp: '2026-07-04' }],
    total_count: 1,
    offset: 0,
    page_size: 200,
  }

  const show = async (route, answer, { first = baseData, type = 'ip_blacklist' } = {}) => {
    // The first list is a GET; paging is a POST to the same address
    const fetch = mockApi({
      '/api/ip_blacklist/list': (url, options) => (options.method === 'POST' ? answer : first),
      ...(route === 'list' ? {} : { [`/api/ip_blacklist/${route}`]: answer })
    })
    render(<IpBlacklist data={{ type }} />)
    await screen.findByText('Blacklisted IPs')
    return () => fetch.mock.calls.filter(([, o]) => o.method === 'POST').map(([url, o]) => [url, JSON.parse(o.body)])
  }

  it('lists what is blocked', async () => {
    await show('list', {})
    expect(screen.getByText('203.0.113.5').closest('tr').textContent).toContain('spam2026-07-04')
    expect(screen.getByText('Showing 1 - 1 of 1')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Guest User' })).toHaveAttribute('href', '/user/Guest User')
  })

  it.each(['ip_blacklist', 'mass_ip_blacklister'])('adds as %s, for the audit log', async (type) => {
    const posts = await show('add', { ...baseData, results: [] }, { type })
    fireEvent.click(screen.getByRole('button', { name: /please blacklist/i }))
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0]).toEqual(['/api/ip_blacklist/add', { source: type, offset: 0, ips: '', reason: '' }])
  })

  it('adds entries (posting source) and renders per-line results + refreshed list', async () => {
    const posts = await show('add', {
      success: 1,
      results: [{ ip: '203.0.113.9', success: 1, message: 'The IP "203.0.113.9" was successfully added to the blacklist.' }],
      entries: [
        { id: 11, ip_address: '203.0.113.9', comment: 'spam2', timestamp: 'x' },
        { id: 10, ip_address: '203.0.113.5', comment: 'spam', timestamp: 'y' },
      ],
      total_count: 2,
      offset: 0,
      page_size: 200,
    })
    fireEvent.change(screen.getByPlaceholderText(/one per line/i), { target: { value: '203.0.113.9' } })
    fireEvent.change(screen.getByPlaceholderText(/reason for blocking/i), { target: { value: 'more spam' } })
    fireEvent.click(screen.getByRole('button', { name: /please blacklist/i }))

    await waitFor(() => expect(posts()[0]?.[0]).toBe('/api/ip_blacklist/add'))
    expect(posts()[0][1]).toMatchObject({ source: 'ip_blacklist', ips: '203.0.113.9', reason: 'more spam' })
    await waitFor(() => expect(screen.getByText(/successfully added/i)).toBeInTheDocument())
    expect(screen.getByText('203.0.113.9')).toBeInTheDocument()
  })

  it('removes an entry and refreshes the list in place', async () => {
    const posts = await show('remove', {
      success: 1,
      message: 'The IP "203.0.113.5" was successfully removed from the blacklist.',
      entries: [],
      total_count: 0,
      offset: 0,
      page_size: 200,
    })
    fireEvent.click(screen.getByRole('button', { name: /^remove$/i }))
    await waitFor(() => expect(posts()[0]?.[0]).toBe('/api/ip_blacklist/remove'))
    expect(posts()[0][1]).toMatchObject({ id: 10, source: 'ip_blacklist' })
    await waitFor(() => expect(screen.getByText(/No blacklisted IPs found/i)).toBeInTheDocument())
  })

  it('paginates via the list endpoint', async () => {
    const posts = await show('list', { success: 1, entries: [{ id: 5, ip_address: '203.0.113.1', comment: 'x', timestamp: 'z' }], total_count: 400, offset: 200, page_size: 200 },
      { first: { ...baseData, total_count: 400 } })
    fireEvent.click(screen.getByRole('button', { name: /Next 200/i }))
    await waitFor(() => expect(posts()[0]?.[0]).toBe('/api/ip_blacklist/list'))
    expect(posts()[0][1]).toMatchObject({ offset: 200 })
    expect(await screen.findByText('203.0.113.1')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /Previous 200/ })).toBeInTheDocument()
  })

  it('shows a refusal with no form', async () => {
    mockApi({ '/api/ip_blacklist/list': { success: 0, error: 'Access denied. This tool is restricted to administrators.' } })
    render(<IpBlacklist data={{ type: 'ip_blacklist' }} />)
    expect(await screen.findByText('Access denied. This tool is restricted to administrators.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })
})
