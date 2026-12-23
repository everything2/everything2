import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TheNodeCrypt from './TheNodeCrypt'

afterEach(() => { delete global.fetch; openAt() })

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
