import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import CoolArchive from './CoolArchive'
import { mockApi } from '../../test-utils'

const params = (url) => Object.fromEntries(new URLSearchParams(url.split('?')[1]))
const asked = () => global.fetch.mock.calls.map(([url]) => params(url))
const writeup = (n) => ({ writeup_id: n, parent_node_id: n + 1000, parent_title: `node ${n}`, writeup_type: 'thing', author_name: 'alice', cooled_by_name: 'bob', cooled_by_id: 2 })
const server = () => mockApi({
  '/api/cool_archive': (url) => {
    const { offset } = params(url)
    return { success: 1, writeups: [writeup(Number(offset) + 1)], has_more: offset === '0' }
  },
})
const titles = () => [...document.querySelectorAll('.cool-archive__writeup-link')].map((a) => a.textContent)

describe('CoolArchive', () => {
  afterEach(() => { delete global.fetch })

  it('lists the latest, and adds the next page to it', async () => {
    server()
    render(<CoolArchive />)
    fireEvent.click(await screen.findByRole('button', { name: 'Load Next 50 Writeups' }))
    expect(await screen.findByText('End of results')).toBeInTheDocument()
    expect(titles()).toEqual(['node 1', 'node 51'])
    expect(asked()).toEqual([0, 50].map((offset) => ({ orderby: 'tstamp DESC', useraction: 'cooled', limit: '50', offset: String(offset) })))
  })

  it("starts with the member's C!s when you come from their homenode", async () => {
    window.location.search = '?foruser=alice'
    server()
    render(<CoolArchive />)
    expect(await screen.findByText('node 1')).toBeInTheDocument()
    expect(screen.getByLabelText('User:')).toHaveValue('alice')
    expect(asked()).toEqual([{ orderby: 'tstamp DESC', useraction: 'cooled', limit: '50', offset: '0', cooluser: 'alice' }])
    window.location.search = ''
  })

  it('needs a name before it sorts by title', async () => {
    server()
    render(<CoolArchive />)
    await screen.findByText('node 1')
    fireEvent.change(screen.getByLabelText('Order by:'), { target: { value: 'title ASC' } })
    expect(await screen.findByText('This sort option requires a username')).toBeInTheDocument()
    expect(asked()).toHaveLength(1)

    fireEvent.change(screen.getByLabelText('Action:'), { target: { value: 'written' } })
    fireEvent.change(screen.getByLabelText('User:'), { target: { value: 'alice ' } })
    fireEvent.click(screen.getByRole('button', { name: 'Search' }))
    expect(await screen.findByText('node 1')).toBeInTheDocument()
    expect(asked().at(-1)).toEqual({ orderby: 'title ASC', useraction: 'written', limit: '50', offset: '0', cooluser: 'alice' })
  })

  it('shows why there is no list', async () => {
    mockApi({ '/api/cool_archive': { success: 0, error: 'User not found' } })
    render(<CoolArchive />)
    expect(await screen.findByText('User not found')).toBeInTheDocument()
  })
})
