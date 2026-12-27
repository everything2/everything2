import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import ClientdevHome from './ClientdevHome'
import fixture from '../../__fixtures__/pagestate/clientdev_home.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
// Renders LinkNode, which is a plain anchor helper (no react-router), so no router provider needed.
describe('ClientdevHome (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<ClientdevHome data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<ClientdevHome data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('ClientdevHome weblog', () => {
  const page = { clients: [] }
  const entry = { node_id: 42, title: 'Client news', author: 'alice', author_id: 7, linkedtime: '2026-01-02 10:00:00', type: 'document' }
  afterEach(() => { delete global.fetch; openAt() })

  it('shows members the entries from ?nextweblog= on, with links either way', async () => {
    openAt('?nextweblog=10')
    const fetch = mockApi({ '/api/clientdev_home': {
      success: 1, weblog_id: 1, can_remove: 0, has_older: 1, has_newer: 1, next_older: 20, next_newer: 0,
      entries: [{ ...entry, content: '<p>See [Coffee] and <form><input name="q"></form><span data-x="1">notes</span></p>' }]
    } })
    const { container } = render(<ClientdevHome data={page} user={{}} />)
    expect(await screen.findByText('Client news')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/clientdev_home?nextweblog=10')
    expect(container.querySelector('a[href="/title/Page?nextweblog=20"]')).not.toBeNull()

    // content goes through the sanitizer, links included
    const box = container.querySelector('.clientdev-home__content')
    expect(box.querySelector('a[href="/title/Coffee"]')).not.toBeNull()
    expect(box.querySelector('form, input, [data-x]')).toBeNull()
    expect(box.textContent).toContain('notes')
  })

  it('leaves it out for everyone else, and never asks for a guest', async () => {
    const fetch = mockApi({ '/api/clientdev_home': { success: 0, error: 'Members of clientdev only' } })
    const { container, unmount } = render(<ClientdevHome data={page} user={{}} />)
    await new Promise((done) => setTimeout(done))
    expect(container.querySelector('.clientdev-home__content')).toBeNull()
    expect(container.textContent).not.toContain('Members of clientdev only')
    unmount()
    fetch.mockClear()
    render(<ClientdevHome data={page} user={{ guest: true }} />)
    expect(fetch).not.toHaveBeenCalled()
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
    const fetchMock = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, node_id: 999 }),
    })
    global.fetch = fetchMock

    const { container, getByDisplayValue } = render(
      <ClientdevHome data={{ clients: [], can_create: true }} e2={{}} user={{ guest: true }} />
    )

    const input = container.querySelector('input[name="node"]')
    fireEvent.change(input, { target: { value: 'My Client' } })

    const form = getByDisplayValue('Register Client').closest('form')
    fireEvent.submit(form)

    // Flush the async handler.
    await Promise.resolve()
    await Promise.resolve()

    expect(fetchMock).toHaveBeenCalledTimes(1)
    const [url, opts] = fetchMock.mock.calls[0]
    expect(url).toBe('/api/node/create')
    expect(JSON.parse(opts.body)).toEqual({ type: 'e2client', title: 'My Client' })
    expect(window.location.href).toBe('/node/999')
  })
})

// Why a removal failed is shown in the window that asked for it (#4585)
describe('ClientdevHome failed removal', () => {
  afterEach(() => { delete global.fetch })

  it.each([
    ["the server's reason", async () => ({ success: 0, error: 'Not your weblog' }), 'Failed to remove entry: Not your weblog'],
    ['a network failure', async () => { throw new Error('offline') }, 'Failed to remove entry: offline'],
  ])('shows %s, keeps the entry and forgets it on Cancel', async (_, answer, text) => {
    global.fetch = jest.fn(async (url, o) => ({
      ok: true,
      json: () => (o?.method === 'DELETE' ? answer() : Promise.resolve({ success: 1, weblog_id: 77, can_remove: 1, entries: [{ node_id: 42, title: 'Big News', author: 'root', linkedtime: '2026-01-02 10:00:00', content: '' }] })),
    }))
    render(<ClientdevHome data={{ clients: [] }} user={{}} />)
    fireEvent.click(await screen.findByTitle('Remove from weblog'))
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(text)
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(screen.getByText('Big News')).toBeInTheDocument()

    fireEvent.click(screen.getByTitle('Remove from weblog'))
    expect(screen.queryByRole('alert')).toBeNull()
  })
})
