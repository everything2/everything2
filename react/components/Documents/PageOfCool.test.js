import React from 'react'
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react'
import PageOfCool from './PageOfCool'
import { mockApi } from '../../test-utils'

const params = (url) => new URLSearchParams(url.split('?')[1])
const node = (n) => ({ node_id: n, title: `node ${n}`, cooled_by_name: n % 2 ? 'an editor' : null })
const server = (extra = {}) => mockApi({
  '/api/page_of_cool/editors': { success: 1, editors: [{ node_id: 7, title: 'Alice' }, { node_id: 8, title: 'Bob' }] },
  '/api/page_of_cool/coolnodes': (url) => {
    const offset = Number(params(url).get('offset') || 0)
    return { success: 1, coolnodes: [node(offset + 1), node(offset + 2)], pagination: { offset, limit: 50, total: 60 } }
  },
  '/api/page_of_cool/endorsements/7': { success: 1, editor_id: 7, editor_name: 'Alice', count: 1, nodes: [{ node_id: 3, title: 'tea', type: 'e2node', writeup_count: 2 }] },
  ...extra,
})
const titles = () => within(screen.getByRole('table')).getAllByRole('link').map((a) => a.textContent)

describe('PageOfCool', () => {
  beforeEach(() => { window.scrollTo = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('lists what was cooled lately, and by whom, a page at a time', async () => {
    server()
    render(<PageOfCool />)
    expect(await screen.findByText('Showing 1 - 50 of 60')).toBeInTheDocument()
    expect(titles()).toEqual(['node 1', 'an editor', 'node 2'])
    expect(screen.getByRole('button', { name: /Previous 50/ })).toBeDisabled()

    fireEvent.click(screen.getByRole('button', { name: /Next 50/ }))
    expect(screen.queryByRole('table')).toBeNull() // not the last page's while the next one loads
    expect(await screen.findByText('Showing 51 - 60 of 60')).toBeInTheDocument()
    expect(titles()).toEqual(['node 51', 'an editor', 'node 52'])
    expect(screen.getByRole('button', { name: /Next 50/ })).toBeDisabled()

    fireEvent.click(screen.getByRole('button', { name: /Previous 50/ }))
    expect(await screen.findByText('Showing 1 - 50 of 60')).toBeInTheDocument()
  })

  it("shows an editor's endorsements, and puts them away again", async () => {
    server()
    render(<PageOfCool />)
    await screen.findByRole('option', { name: 'Alice' })
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '7' } })
    const link = await screen.findByRole('link', { name: 'tea' })
    expect(link.closest('li')).toHaveTextContent('tea - 2 writeups')
    expect(screen.getByText(/has endorsed 1 node$/)).toBeInTheDocument()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '' } })
    await waitFor(() => expect(screen.queryByRole('link', { name: 'tea' })).toBeNull())
  })

  it('says why there is no list, and still offers the editors', async () => {
    server({ '/api/page_of_cool/coolnodes': { success: 0, error: 'coolnodes nodegroup not found' } })
    render(<PageOfCool />)
    expect(await screen.findByText('coolnodes nodegroup not found')).toBeInTheDocument()
    expect(await screen.findByRole('option', { name: 'Bob' })).toBeInTheDocument()
  })
})
