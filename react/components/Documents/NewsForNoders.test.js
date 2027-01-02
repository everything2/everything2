import React from 'react'
import { render, screen, waitFor, fireEvent } from '@testing-library/react'
import NewsForNoders from './NewsForNoders'

// #4543: fetch-driven. GET /api/news_for_noders on mount; older/newer nav refetches in place via
// history.pushState. Admin/owner removal DELETEs /api/weblog/:weblog_id/:node_id.

const setLocation = (href) => {
  const u = new URL(href)
  window.location.href = href
  window.location.pathname = u.pathname
  window.location.search = u.search
}
const listFetch = (payload) => jest.fn(() => Promise.resolve({ json: () => Promise.resolve(payload) }))
const entry = { node_id: 42, title: 'Big News', author: 'alice', author_id: 7, linkedtime: '2026-01-02 10:00:00', content: 'the story', type: 'document' }

beforeEach(() => setLocation('http://localhost/?node_id=500'))
afterEach(() => { delete global.fetch; jest.restoreAllMocks() })

describe('NewsForNoders — fetch (#4543)', () => {
  it('renders entries fetched from the API', async () => {
    global.fetch = listFetch({ success: 1, entries: [entry], weblog_id: 1, can_remove: false, has_older: false, has_newer: false })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.textContent).toMatch(/Big News/))
    expect(container.textContent).toMatch(/alice/)
    expect(container.textContent).toMatch(/the story/)
    expect(global.fetch.mock.calls[0][0]).toMatch(/^\/api\/news_for_noders/)
  })

  it('renders entry content through the content sanitizer, links included', async () => {
    const content = '<p>Read [Coffee] and <form><input name="q"></form><span data-x="1">more</span></p>'
    global.fetch = listFetch({ success: 1, entries: [{ ...entry, content }], weblog_id: 1 })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.querySelector('.news-for-noders__content')).not.toBeNull())
    const box = container.querySelector('.news-for-noders__content')
    expect(box.querySelector('a[href="/title/Coffee"]')).not.toBeNull()
    expect(box.querySelector('form, input, [data-x]')).toBeNull()
    expect(box.textContent).toContain('more')
  })

  it('renders the empty state', async () => {
    global.fetch = listFetch({ success: 1, entries: [], weblog_id: 1 })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.textContent).toMatch(/No news entries found/i))
  })

  it('renders the no_news_group error', async () => {
    global.fetch = listFetch({ success: 0, state: 'no_news_group', entries: [] })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.textContent).toMatch(/News usergroup not found/i))
  })

  it('shows the remove button only when can_remove', async () => {
    global.fetch = listFetch({ success: 1, entries: [entry], weblog_id: 1, can_remove: true })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.textContent).toMatch(/Big News/))
    expect(container.querySelector('.news-for-noders__remove-button')).toBeTruthy()
  })

  it('paginates older in place: refetches with nextweblog, pushes URL, no reload', async () => {
    const pushSpy = jest.spyOn(window.history, 'pushState').mockImplementation(() => {})
    global.fetch = listFetch({ success: 1, entries: [entry], weblog_id: 1, has_older: true, next_older: 20 })
    const { getByText } = render(<NewsForNoders />)
    await waitFor(() => expect(getByText(/older/i)).toBeInTheDocument())
    // Its address works on its own: opened in a new tab, or followed by a search engine
    expect(getByText(/older/i)).toHaveAttribute('href', '/node/superdoc/News for noders. Stuff that matters.?nextweblog=20')

    fireEvent.click(getByText(/older/i))
    await waitFor(() => expect(global.fetch.mock.calls.length).toBe(2))
    expect(window.location.href).toBe('http://localhost/?node_id=500') // no reload
    expect(global.fetch.mock.calls[1][0]).toContain('nextweblog=20')
    expect(pushSpy.mock.calls[pushSpy.mock.calls.length - 1][2]).toContain('nextweblog=20')
  })

  it('removes an entry via DELETE and drops it from the list', async () => {
    global.fetch = jest.fn((url, opts) =>
      (opts && opts.method === 'DELETE')
        ? Promise.resolve({ json: () => Promise.resolve({ success: 1 }) })
        : Promise.resolve({ json: () => Promise.resolve({ success: 1, entries: [entry], weblog_id: 77, can_remove: true }) })
    )
    const { container, getByText, queryByText } = render(<NewsForNoders />)
    await waitFor(() => expect(container.querySelector('.news-for-noders__remove-button')).toBeTruthy())

    fireEvent.click(container.querySelector('.news-for-noders__remove-button'))
    fireEvent.click(getByText('Remove')) // confirm in the modal
    await waitFor(() => expect(queryByText('Big News')).not.toBeInTheDocument())
    const del = global.fetch.mock.calls.find((c) => c[1] && c[1].method === 'DELETE')
    expect(del[0]).toBe('/api/weblog/77/42')
  })
})

// One date style across lists (#4875): News used "Fri Jan 02 2026 10:00:00"
describe('NewsForNoders date', () => {
  it('uses the shared list date and time', async () => {
    global.fetch = listFetch({ success: 1, entries: [entry], weblog_id: 1 })
    const { container } = render(<NewsForNoders />)
    await waitFor(() => expect(container.querySelector('.news-for-noders__date')).not.toBeNull())
    expect(container.querySelector('.news-for-noders__date').textContent).toBe('Jan 2, 2026, 10:00 AM')
  })
})

// Why a removal failed is shown in the window that asked for it (#4585)
describe('NewsForNoders failed removal', () => {
  afterEach(() => { delete global.fetch })

  it.each([
    ["the server's reason", async () => ({ success: 0, error: 'Not your weblog' }), 'Failed to remove entry: Not your weblog'],
    ['a network failure', async () => { throw new Error('offline') }, 'Failed to remove entry: offline'],
  ])('shows %s, keeps the entry and forgets it on Cancel', async (_, answer, text) => {
    global.fetch = jest.fn(async (url, o) => {
      const body = o?.method === 'DELETE' ? await answer() : { success: 1, weblog_id: 77, can_remove: 1, entries: [{ node_id: 42, title: 'Big News', author: 'root', linkedtime: '2026-01-02 10:00:00', content: '' }] }
      return { ok: true, json: async () => body }
    })
    render(<NewsForNoders />)
    fireEvent.click(await screen.findByTitle('Remove from weblog'))
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(text)
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(screen.getByText('Big News')).toBeInTheDocument()

    fireEvent.click(screen.getByTitle('Remove from weblog'))
    expect(screen.queryByRole('alert')).toBeNull()
  })
})
