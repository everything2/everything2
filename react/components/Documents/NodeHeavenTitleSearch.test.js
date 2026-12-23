import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import NodeHeavenTitleSearch from './NodeHeavenTitleSearch'

afterEach(() => { delete global.fetch; openAt() })

describe('NodeHeavenTitleSearch', () => {
  it('asks for nothing until a title is searched', () => {
    const fetch = mockApi()
    const { container } = render(<NodeHeavenTitleSearch />)
    expect(container.querySelector('input[name="heaventitle"]').value).toBe('')
    expect(fetch).not.toHaveBeenCalled()
  })

  it('shows what was found for ?heaventitle=', async () => {
    openAt('?heaventitle=lost%20node')
    const fetch = mockApi({ '/api/node_heaven_title_search': {
      success: 1, search_title: 'lost node', total_count: 1, self_kill_count: 0, visit_node_id: 3,
      results: [{ node_id: 77, title: 'lost node', createtime: '2001-01-01 00:00:00', reputation: 2, killa_id: 5, killa_title: 'reaper' }]
    } })
    const { container } = render(<NodeHeavenTitleSearch />)
    expect(await screen.findByText('reaper')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/node_heaven_title_search?heaventitle=lost+node')
    expect(container.querySelector('input[name="heaventitle"]').value).toBe('lost node')
  })

  it('shows the refusal', async () => {
    openAt('?heaventitle=x')
    mockApi({ '/api/node_heaven_title_search': { success: 0, error: 'Access denied.' } })
    render(<NodeHeavenTitleSearch />)
    expect(await screen.findByText('Access denied.')).toBeInTheDocument()
  })
})
