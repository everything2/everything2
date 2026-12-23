import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import NodeParameterEditorPage from './NodeParameterEditorPage'

afterEach(() => { delete global.fetch; openAt() })

describe('NodeParameterEditorPage', () => {
  it.each(['', '?for_node=abc'])('needs a node (%s)', (search) => {
    openAt(search)
    const fetch = mockApi()
    render(<NodeParameterEditorPage />)
    expect(screen.getByText(/No node to check the parameters for/)).toBeInTheDocument()
    expect(fetch).not.toHaveBeenCalled()
  })

  it('opens the editor on the node in ?for_node=', async () => {
    openAt('?for_node=113')
    const fetch = mockApi({ '/api/node_parameter': {
      success: 1, node: { node_id: 113, title: 'root', type: 'user' },
      available_parameters: [{ name: 'prevent_nuke', description: 'Keeps it from being nuked' }],
      current_parameters: [{ name: 'prevent_nuke', value: '1' }]
    } })
    render(<NodeParameterEditorPage />)
    expect(await screen.findByText(/root/)).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/node_parameter?node_id=113')
    expect(screen.getAllByText(/prevent_nuke/).length).toBeGreaterThan(0)
  })

  it('shows the refusal', async () => {
    openAt('?for_node=113')
    mockApi({ '/api/node_parameter': { success: 0, error: 'Access denied. Administrators only.' } })
    render(<NodeParameterEditorPage />)
    expect(await screen.findByText(/Administrators only/)).toBeInTheDocument()
  })
})
