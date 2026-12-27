import React from 'react'
import { fireEvent, screen } from '@testing-library/react'
import { showPage } from '../../test-utils'
import CacheDump from './CacheDump'

const show = (answer) => showPage(<CacheDump />, '/api/cache_dump', { success: 1, ...answer })

describe('CacheDump', () => {
  it('shows the process, how full its cache is and what is in it', async () => {
    const { container } = await show({
      process_id: 4242, cache_size: 50, max_size: 200, num_permanent: 1,
      nodes: [{ node_id: 1, title: 'nodetype', type: 'nodetype', permanent: 1 }, { node_id: 113, title: 'root', type: 'user', permanent: 0 }],
      type_stats: [{ type: 'nodetype', count: 1 }, { type: 'user', count: 1 }],
      perf_stats: [{ type: 'user', hits: 9, misses: 1, evictions: 0, stale: 0, hit_rate: '90.0' }],
    })
    expect(container.textContent).toContain('4242')
    expect(container.textContent).toContain('50 / 200 nodes (25% utilized)')
    expect(screen.getByText('root')).toBeInTheDocument()

    fireEvent.click(screen.getByRole('checkbox'))
    expect(screen.queryByText('root')).toBeNull()
  })
  it("says why it can't", async () => {
    const { container } = await show({ success: 0, error: 'This page is restricted to administrators.' })
    expect(container.textContent).toBe('This page is restricted to administrators.')
  })
  it('names a member that has been deleted', async () => {
    const group = { group_id: 1, group_title: 'crew', group_type: 'usergroup', member_count: 2, members: [{ node_id: 5, title: 'someone', type: 'user' }, { node_id: 6, deleted: 1 }] }
    const { container } = await show({ group_cache: [group], group_cache_size: 1 })
    fireEvent.click(container.querySelector('.cache-dump__expand-link'))
    const members = [...container.querySelectorAll('.cache-dump__member-list li')].map((li) => li.textContent)
    expect(members).toEqual(['someone (user)', '(deleted node 6) (unknown)'])
  })
})
