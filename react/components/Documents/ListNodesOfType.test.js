import React from 'react'
import { fireEvent, screen, waitFor, render, mockApi, openAt } from '../../test-utils'
import ListNodesOfType from './ListNodesOfType'

const TYPES = { success: 1, node_types: [{ node_id: 9, title: 'nodelet' }, { node_id: 14, title: 'document' }], default_type: 0 }
const node = (id, more = {}) => ({ node_id: id, title: `node ${id}`, author_user: 5, author_name: 'alice', createtime: '2026-01-02 03:04:05', can_edit: 0, ...more })
const list = (nodes = [], more = {}) => ({ success: true, nodes, total: nodes.length, page_size: 60, ...more })

const show = async (types = TYPES, answer = list()) => {
  mockApi({ '/api/list_nodes/types': types, '/api/list_nodes/list': answer, '/api/preferences/set': {} })
  const view = render(<ListNodesOfType data={{ type: 'list_nodes_of_type' }} user={{ node_id: 424242 }} />)
  await waitFor(() => expect(view.container.textContent).not.toMatch(/Loading/))
  return view
}
const asked = (path) => global.fetch.mock.calls.filter(([url]) => url.split('?')[0] === path)
const saved = () => asked('/api/preferences/set').map(([, { body }]) => JSON.parse(body))
const query = () => Object.fromEntries(new URLSearchParams(asked('/api/list_nodes/list').pop()[0].split('?')[1]))
const typeMenu = () => screen.getByLabelText(/nodetype/)

let originalLocation
beforeEach(() => { originalLocation = window.location; delete window.location; openAt() })
afterEach(() => { window.location = originalLocation; delete global.fetch })

describe('ListNodesOfType', () => {
  it('waits for a type to be chosen, then lists it and remembers it (#4416)', async () => {
    const { container } = await show(TYPES, list([node(7), node(8, { can_edit: 1 })]))
    expect(typeMenu()).toHaveValue('')
    expect(asked('/api/list_nodes/list')).toEqual([])

    fireEvent.change(typeMenu(), { target: { value: '9' } })
    expect(await screen.findByRole('link', { name: 'node 7' })).toHaveAttribute('href', '/?node_id=7')
    expect(query()).toMatchObject({ type_id: '9', offset: '0' })
    expect(saved()).toEqual([{ ListNodesOfType_Type: '9' }])
    expect(screen.getAllByRole('link', { name: 'edit' }).map((a) => a.getAttribute('href'))).toEqual(['/?node_id=8&displaytype=edit'])
    expect(container.textContent).toContain('Found 2 nodes. (Showing items 1 to 2.)')
    expect(container.textContent).toContain('Listing as user 424242.')
  })

  it('opens on the type they chose last', async () => {
    await show({ ...TYPES, default_type: 14 })
    await waitFor(() => expect(query().type_id).toBe('14'))
    expect(typeMenu()).toHaveValue('14')
    expect(saved()).toEqual([])
  })

  it.each([
    ['one in the list', '14', [{ ListNodesOfType_Type: '14' }]],
    ['one that is not', '99999', []],
    ['something else', '14abc', []],
  ])('follows a link to a type: %s', async (_, type, remembered) => {
    openAt(`?setvars_ListNodesOfType_Type=${type}`)
    await show()
    expect(typeMenu()).toHaveValue(remembered.length ? type : '')
    expect(saved()).toEqual(remembered)
  })

  it('sorts, filters and pages', async () => {
    await show({ ...TYPES, default_type: 9 }, list([node(7)], { total: 130 }))
    fireEvent.change(screen.getByLabelText(/sort: 1/), { target: { value: 'nameA' } })
    fireEvent.change(screen.getByPlaceholderText('username'), { target: { value: 'alice' } })
    fireEvent.click(screen.getByRole('checkbox'))
    fireEvent.click(await screen.findByRole('button', { name: 'next 60' }))
    await waitFor(() => expect(query()).toEqual({ type_id: '9', sort1: 'nameA', sort2: '0', offset: '60', filter_user_not: '1', filter_user: 'alice' }))
    fireEvent.click(await screen.findByRole('button', { name: 'prev 60' }))
    await waitFor(() => expect(query().offset).toBe('0'))
  })

  it('says when there are none, or why it failed', async () => {
    await show({ ...TYPES, default_type: 9 })
    expect(await screen.findByText('No nodes found for this type.')).toBeInTheDocument()
    mockApi({ '/api/list_nodes/list': { success: 0, error: 'Invalid type ID' }, '/api/preferences/set': {} })
    fireEvent.change(typeMenu(), { target: { value: '14' } })
    expect(await screen.findByText('Invalid type ID')).toBeInTheDocument()
  })

  it('turns everyone else away', async () => {
    const { container } = await show({ success: 0, error: 'Access denied' })
    expect(container.textContent).toBe('Sorry, cowboy. You must be at least this tall to ride the Node Type Lister!')
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })
})
