import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import WhoIsDoingWhat from './WhoIsDoingWhat'

afterEach(() => { delete global.fetch; openAt() })

const node = (id, type) => ({ node_id: id, title: `n${id}`, type, author: 'a', author_id: 9, createtime: '2026-12-01 10:00:00' })
const summary = () => document.querySelector('.who-is-doing-what__summary').textContent

describe('WhoIsDoingWhat', () => {
  it('turns anyone but admins away by name, asking for nothing (#4399)', () => {
    const fetch = mockApi()
    const { container } = render(<WhoIsDoingWhat e2={{}} user={{ title: 'CuriousGeorge', editor: true }} />)
    expect(container.textContent).toContain('Curiosity killed the cat, this means YOU CuriousGeorge')
    expect(fetch).not.toHaveBeenCalled()
  })

  it('lists the nodes of the last ?days=, counting each type (#4875)', async () => {
    openAt('?days=5')
    const nodes = [node(1, 'category'), node(2, 'category'), node(3, 'writeup'), node(4, 'writeup'), node(5, 'e2node')]
    const fetch = mockApi({ '/api/who_is_doing_what': { success: 1, nodes, days: 5, node_count: 5 } })
    render(<WhoIsDoingWhat e2={{}} user={{ admin: true, title: 'root' }} />)
    expect(await screen.findByText('n1')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/who_is_doing_what?days=5')
    expect(screen.getByDisplayValue('5')).toBeInTheDocument()
    expect(summary()).toContain('5 nodes created in the last 5 days')
    expect(summary()).toContain('2 categories')
    expect(summary()).toContain('2 writeups')
    expect(summary()).toContain('1 e2node')
  })

  it('looks back two days by default, and says "1 node" for one', async () => {
    const fetch = mockApi({ '/api/who_is_doing_what': { success: 1, nodes: [node(1, 'writeup')], days: 1, node_count: 1 } })
    render(<WhoIsDoingWhat e2={{}} user={{ admin: true, title: 'root' }} />)
    await screen.findByText('n1')
    expect(fetch.mock.calls[0][0]).toBe('/api/who_is_doing_what?days=2')
    expect(summary()).toMatch(/^1 node created in the last 1 day/)
  })
})
