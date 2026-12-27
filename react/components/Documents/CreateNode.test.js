import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import CreateNode from './CreateNode'

afterEach(() => { delete global.fetch; openAt() })

const nodetypes = [{ node_id: 3, title: 'document' }, { node_id: 116, title: 'e2node' }, { node_id: 14, title: 'superdoc' }]

const show = async (created = { success: 1, node_id: 999 }) => {
  const fetch = mockApi({ '/api/nodetypes': { success: 1, nodetypes }, '/api/node/create': created })
  const { container } = render(<CreateNode />)
  await screen.findByRole('button', { name: 'Create It!' })
  return { name: container.querySelector('input[name="node"]'), type: screen.getByRole('combobox'), form: container.querySelector('form'),
    sent: () => JSON.parse(fetch.mock.calls.find(([url]) => url === '/api/node/create')[1].body) }
}

describe('CreateNode', () => {
  it('offers every type, starting with e2node', async () => {
    const { type, name } = await show()
    expect([...type.options].map((o) => o.textContent)).toEqual(['document', 'e2node', 'superdoc'])
    expect(type).toHaveValue('116')
    expect(name).toHaveValue('')
  })

  it('starts with ?newtitle=', async () => {
    openAt('?newtitle=A%20%26%20B')
    expect((await show()).name).toHaveValue('A & B')
  })

  it.each([[null, 116], ['14', '14']])('creates the node and opens it (type chosen: %s)', async (chosen, sent) => {
    const page = await show()
    fireEvent.change(page.name, { target: { value: 'My New Node' } })
    if (chosen) fireEvent.change(page.type, { target: { value: chosen } })
    fireEvent.submit(page.form)
    await waitFor(() => expect(window.location.href).toBe('/node/999'))
    expect(page.sent()).toEqual({ type: sent, title: 'My New Node' })
  })

  it('shows why it could not', async () => {
    const page = await show({ success: 0, error: 'That title is taken' })
    fireEvent.submit(page.form)
    expect(await screen.findByText('That title is taken')).toBeInTheDocument()
  })

  it('shows a refusal instead of the form', async () => {
    mockApi({ '/api/nodetypes': { success: 0, error: 'This page is restricted to administrators.' } })
    render(<CreateNode />)
    expect(await screen.findByText('This page is restricted to administrators.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })
})
