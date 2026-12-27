import React from 'react'
import { render, waitFor, fireEvent } from '@testing-library/react'
import EverythingPublicationDirectory from './EverythingPublicationDirectory'

// Fetch-driven (#4557): the Page is a pure gate; the thepub||admin gate lives in
// GET /api/everything_publication_directory.
const jsonFetch = (p) => jest.fn(() => Promise.resolve({ json: () => Promise.resolve(p) }))
afterEach(() => { delete global.fetch; jest.restoreAllMocks() })

describe('EverythingPublicationDirectory (fetch-driven #4557)', () => {
  it('renders debates for a permitted member', async () => {
    global.fetch = jsonFetch({
      success: 1,
      debates: [{ node_id: 5, title: 'A Debate', author_id: 7, author_title: 'alice',
                  created: '1/2/2026', latest_time: '3/4/2026', restricted_id: 1797556, restricted_title: 'thepub' }]
    })
    const { container } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.textContent).toMatch(/A Debate/))
    expect(global.fetch.mock.calls[0][0]).toMatch(/^\/api\/everything_publication_directory/)
    expect(container.textContent).toMatch(/alice/)
  })

  it('shows the restriction message on permission denied', async () => {
    global.fetch = jsonFetch({ success: 0, state: 'permission' })
    const { container } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.textContent).toMatch(/restricted to thepub/i))
    expect(container.textContent).not.toMatch(/A Debate/)
  })

  // Debate creation still goes through the generic node API (#4340) — unchanged by #4557, kept covered.
  it('creates a debate via /api/node/create and redirects to /node/<id>', async () => {
    delete window.location
    window.location = { href: '' }
    global.fetch = jest.fn((url) =>
      Promise.resolve({
        ok: true,
        json: () => Promise.resolve(
          String(url).includes('/api/node/create')
            ? { success: 1, node_id: 777 }
            : { success: 1, debates: [] }
        )
      })
    )
    const { container } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.querySelector('.e2-pub-directory__input')).toBeTruthy())

    fireEvent.change(container.querySelector('.e2-pub-directory__input'), { target: { value: 'New Debate' } })
    fireEvent.submit(container.querySelector('.e2-pub-directory__create-form form'))

    await waitFor(() => expect(window.location.href).toBe('/node/777'))
    const create = global.fetch.mock.calls.find((c) => String(c[0]).includes('/api/node/create'))
    expect(JSON.parse(create[1].body)).toEqual({ type: 'debate', title: 'New Debate' })
  })

  it('does not call the API when the title is empty', async () => {
    global.fetch = jsonFetch({ success: 1, debates: [] })
    const { container, getByRole } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.querySelector('.e2-pub-directory__input')).toBeTruthy())

    fireEvent.change(container.querySelector('.e2-pub-directory__input'), { target: { value: '  ' } })
    fireEvent.submit(container.querySelector('.e2-pub-directory__create-form form'))

    expect(getByRole('alert')).toHaveTextContent('Please enter a title for the new discussion')
    expect(global.fetch.mock.calls.some((c) => String(c[0]).includes('/api/node/create'))).toBe(false)
  })

  it('says why a debate was refused, and clears it on the next try', async () => {
    const answers = [{ success: 1, debates: [] }, { success: 0, error: 'That title is taken' }, { success: 1, node_id: 778 }]
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => answers.shift() }))
    const { container, findByRole, queryByRole } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.querySelector('.e2-pub-directory__input')).toBeTruthy())
    const submit = () => fireEvent.submit(container.querySelector('.e2-pub-directory__create-form form'))
    fireEvent.change(container.querySelector('.e2-pub-directory__input'), { target: { value: 'Old Debate' } })
    submit()
    expect(await findByRole('alert')).toHaveTextContent('That title is taken')
    expect(container.querySelector('.e2-pub-directory__input')).toHaveValue('Old Debate')
    submit()
    await waitFor(() => expect(queryByRole('alert')).toBeNull())
  })

  it('says so when the request for a new debate fails', async () => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ success: 1, debates: [] }) }))
    const { container, findByRole } = render(<EverythingPublicationDirectory />)
    await waitFor(() => expect(container.querySelector('.e2-pub-directory__input')).toBeTruthy())
    global.fetch.mockRejectedValue(new Error('offline'))
    fireEvent.change(container.querySelector('.e2-pub-directory__input'), { target: { value: 'New Debate' } })
    fireEvent.submit(container.querySelector('.e2-pub-directory__create-form form'))
    expect(await findByRole('alert')).toHaveTextContent('Could not create the discussion')
  })
})
