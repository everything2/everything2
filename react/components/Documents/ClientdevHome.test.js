import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import ClientdevHome from './ClientdevHome'

const CLIENTS = { success: 1, clients: [{ node_id: 5, title: 'E2 Offline', version: '1.2' }], nwing: { node_id: 6, title: 'N-Wing' } }

describe('ClientdevHome clients', () => {
  afterEach(() => { delete global.fetch })
  const show = async (user, answer = CLIENTS) => {
    mockApi({ '/api/clientdev_home/clients': answer, '/api/clientdev_home': { success: 0, error: 'no' } })
    const { container } = render(<ClientdevHome user={user} />)
    await waitFor(() => expect(container.textContent).not.toContain('Loading'))
    return container
  }
  it('lists them for a guest, with no form', async () => {
    const page = await show({ guest: true })
    expect(page.querySelector('tbody').textContent).toBe('E2 Offline1.2')
    expect(page.textContent).toContain('N-Wing')
    expect(page.querySelector('form')).toBeNull()
  })
  it('offers administrators the form', async () => {
    expect((await show({ admin: true })).querySelector('form')).not.toBeNull()
  })
  it('does without an N-Wing group', async () => {
    expect((await show({}, { ...CLIENTS, nwing: null })).textContent).not.toContain('N-Wing')
  })
})

describe('ClientdevHome weblog', () => {
  const entry = { node_id: 42, title: 'Client news', author: 'alice', author_id: 7, linkedtime: '2026-01-02 10:00:00', type: 'document' }
  afterEach(() => { delete global.fetch; openAt() })

  it('shows members the entries from ?nextweblog= on, with links either way', async () => {
    openAt('?nextweblog=10')
    const fetch = mockApi({ '/api/clientdev_home/clients': CLIENTS, '/api/clientdev_home': {
      success: 1, weblog_id: 1, can_remove: 0, has_older: 1, has_newer: 1, next_older: 20, next_newer: 0,
      entries: [{ ...entry, content: '<p>See [Coffee] and <form><input name="q"></form><span data-x="1">notes</span></p>' }]
    } })
    const { container } = render(<ClientdevHome user={{}} />)
    expect(await screen.findByText('Client news')).toBeInTheDocument()
    expect(fetch.mock.calls.map(([url]) => url)).toContain('/api/clientdev_home?nextweblog=10')
    expect(container.querySelector('a[href="/title/Page?nextweblog=20"]')).not.toBeNull()

    // content goes through the sanitizer, links included
    const box = container.querySelector('.clientdev-home__content')
    expect(box.querySelector('a[href="/title/Coffee"]')).not.toBeNull()
    expect(box.querySelector('form, input, [data-x]')).toBeNull()
    expect(box.textContent).toContain('notes')
  })

  it('leaves it out for everyone else, and never asks for a guest', async () => {
    const fetch = mockApi({ '/api/clientdev_home/clients': CLIENTS, '/api/clientdev_home': { success: 0, error: 'Members of clientdev only' } })
    const { container, unmount } = render(<ClientdevHome user={{}} />)
    await new Promise((done) => setTimeout(done))
    expect(container.querySelector('.clientdev-home__content')).toBeNull()
    expect(container.textContent).not.toContain('Members of clientdev only')
    unmount()
    fetch.mockClear()
    render(<ClientdevHome user={{ guest: true }} />)
    await screen.findByText('E2 Offline')
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/clientdev_home/clients'])
  })
})

// Register-client create-form migration: op=new -> POST /api/node/create (#4340 Phase 2).
describe('ClientdevHome register-client create form', () => {
  let originalLocation
  beforeEach(() => {
    originalLocation = window.location
    delete window.location
    window.location = { href: '' }
  })
  afterEach(() => {
    window.location = originalLocation
    jest.restoreAllMocks()
  })

  it('POSTs to /api/node/create and redirects on success', async () => {
    const fetchMock = mockApi({ '/api/clientdev_home/clients': CLIENTS, '/api/node/create': { success: 1, node_id: 999 } })

    const { container, getByDisplayValue, findByDisplayValue } = render(<ClientdevHome user={{ admin: true }} />)
    await findByDisplayValue('Register Client')

    const input = container.querySelector('input[name="node"]')
    fireEvent.change(input, { target: { value: 'My Client' } })

    const form = getByDisplayValue('Register Client').closest('form')
    fireEvent.submit(form)

    await waitFor(() => expect(window.location.href).toBe('/node/999'))
    const posts = fetchMock.mock.calls.filter(([, options]) => options?.method === 'POST')
    expect(posts).toHaveLength(1)
    const [url, opts] = posts[0]
    expect(url).toBe('/api/node/create')
    expect(JSON.parse(opts.body)).toEqual({ type: 'e2client', title: 'My Client' })
  })
})

// Why a removal failed is shown in the window that asked for it (#4585)
describe('ClientdevHome failed removal', () => {
  afterEach(() => { delete global.fetch })

  it.each([
    ["the server's reason", async () => ({ success: 0, error: 'Not your weblog' }), 'Failed to remove entry: Not your weblog'],
    ['a network failure', async () => { throw new Error('offline') }, 'Failed to remove entry: offline'],
  ])('shows %s, keeps the entry and forgets it on Cancel', async (_, answer, text) => {
    global.fetch = jest.fn(async (url, o) => {
      const body = o?.method === 'DELETE' ? await answer() : { ...CLIENTS, success: 1, weblog_id: 77, can_remove: 1, entries: [{ node_id: 42, title: 'Big News', author: 'root', linkedtime: '2026-01-02 10:00:00', content: '' }] }
      return { ok: true, json: async () => body }
    })
    render(<ClientdevHome user={{}} />)
    fireEvent.click(await screen.findByTitle('Remove from weblog'))
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(text)
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(screen.getByText('Big News')).toBeInTheDocument()

    fireEvent.click(screen.getByTitle('Remove from weblog'))
    expect(screen.queryByRole('alert')).toBeNull()
  })
})
