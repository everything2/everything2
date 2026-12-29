import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TheNodeCrypt from './TheNodeCrypt'

afterEach(() => { delete global.fetch; jest.restoreAllMocks(); openAt() })

const coffin = (extra) => ({
  success: 1, viewing_coffin: 1, coffin_id: 2055267, is_resurrected: 0, lab_id: 20,
  fields: [{ key: 'title', value: 'An old test document', is_node_id: 0 }], field_count: 1, ...extra
})

describe('TheNodeCrypt', () => {
  it('lists the deleted nodes, each linking to its coffin', async () => {
    openAt('?node_id=10')
    const fetch = mockApi({ '/api/the_node_crypt': {
      success: 1, count: 1,
      items: [{ node_id: 77, title: 'Gone', type_id: 3, type_title: 'document', author_id: 0, killa_id: 0 }]
    } })
    render(<TheNodeCrypt />)
    expect((await screen.findByText('Gone')).getAttribute('href')).toBe('/title/Page?node_id=10&opencoffin=77')
    expect(fetch.mock.calls[0][0]).toBe('/api/the_node_crypt')
  })

  const page = (startat, extra) => ({
    success: 1, count: 250, startat, page_size: 100,
    items: [{ node_id: 77, title: 'Gone', type_id: 3, type_title: 'document', author_id: 0, killa_id: 0 }], ...extra
  })
  const href = (name) => screen.queryAllByText(name).map((link) => link.getAttribute('href'))

  it('shows a page of the list, with links to the ones beside it', async () => {
    openAt('?node_id=10&startat=100&find=on')
    const fetch = mockApi({ '/api/the_node_crypt': page(100) })
    render(<TheNodeCrypt />)
    expect((await screen.findByText('Gone')).getAttribute('href')).toBe('/title/Page?node_id=10&startat=100&find=on&opencoffin=77')
    expect(fetch.mock.calls[0][0]).toBe('/api/the_node_crypt?find=on&startat=100')
    expect(href('← Previous')).toEqual(Array(2).fill('/title/Page?node_id=10&find=on'))
    expect(href('Next →')).toEqual(Array(2).fill('/title/Page?node_id=10&startat=200&find=on'))
    expect(screen.getByText('number of items: 250')).toBeInTheDocument()
  })

  it('has no links past either end, or when it all fits', async () => {
    openAt('?startat=200')
    mockApi({ '/api/the_node_crypt': page(200) })
    const last = render(<TheNodeCrypt />)
    await screen.findByText('Gone')
    expect(href('Next →')).toEqual([])
    expect(href('← Previous')).toHaveLength(2)
    last.unmount()

    openAt()
    mockApi({ '/api/the_node_crypt': page(0, { count: 1 }) })
    const { container } = render(<TheNodeCrypt />)
    await screen.findByText('Gone')
    expect(container.querySelector('.node-crypt__pages')).toBeNull()
  })

  it('finds nodes by their title, from the first page on, and goes back', async () => {
    openAt('?node_id=10&startat=100')
    jest.spyOn(window.history, 'pushState').mockImplementation((_state, _title, href) => openAt(href.slice(href.indexOf('?'))))
    const fetch = mockApi({ '/api/the_node_crypt': page(100) })
    render(<TheNodeCrypt />)
    await screen.findByText('Gone')
    fireEvent.change(screen.getByLabelText('Title contains:'), { target: { value: ' gone ' } })
    fireEvent.click(screen.getByText('Find'))
    await waitFor(() => expect(fetch.mock.calls.at(-1)[0]).toBe('/api/the_node_crypt?find=gone'))
    expect(window.location.search).toBe('?node_id=10&find=gone')

    openAt('?node_id=10&startat=100')
    fireEvent.popState(window)
    await waitFor(() => expect(fetch.mock.calls.at(-1)[0]).toBe('/api/the_node_crypt?startat=100'))
    expect(screen.getByLabelText('Title contains:').value).toBe('')
  })

  it('opens the coffin in the address, and offers RESURRECT for a copy that can come back', async () => {
    openAt('?node_id=10&opencoffin=2055267')
    const fetch = mockApi({ '/api/the_node_crypt': coffin({ resurrect_refusal: null }) })
    const { container } = render(<TheNodeCrypt />)
    expect((await screen.findByText('RESURRECT')).getAttribute('href')).toBe('/?node_id=20&olde2nodeid=2055267')
    expect(fetch.mock.calls[0][0]).toBe('/api/the_node_crypt?opencoffin=2055267')
    expect(screen.getByText('close the coffin').getAttribute('href')).toBe('/title/Page?node_id=10')
    expect(container.querySelector('.node-crypt__refusal')).toBeNull()
  })

  it('shows why in place of RESURRECT for a copy that cannot (#4717)', async () => {
    openAt('?opencoffin=2055267')
    mockApi({ '/api/the_node_crypt': coffin({ resurrect_refusal: 'Its type, restricted_testdoc, no longer exists.' }) })
    const { container } = render(<TheNodeCrypt />)
    expect(await screen.findByText('An old test document')).toBeInTheDocument()
    expect(screen.queryByText('RESURRECT')).toBeNull()
    expect(container.querySelector('.node-crypt__refusal').textContent).toBe(
      "This node can't be resurrected. Its type, restricted_testdoc, no longer exists."
    )
  })

  it('shows the refusal', async () => {
    mockApi({ '/api/the_node_crypt': { success: 0, error: 'This page is restricted to administrators.' } })
    render(<TheNodeCrypt />)
    expect(await screen.findByText('This page is restricted to administrators.')).toBeInTheDocument()
  })
})
