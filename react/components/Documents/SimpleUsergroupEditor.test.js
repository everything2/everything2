import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import SimpleUsergroupEditor from './SimpleUsergroupEditor'

afterEach(() => { delete global.fetch; openAt() })

const group = {
  success: 1,
  usergroups: [{ node_id: 100, title: 'Test Group' }, { node_id: 101, title: 'Other Group' }],
  selected_usergroup: { node_id: 100, title: 'Test Group' },
  members: [{ node_id: 5, title: 'alice' }, { node_id: 6, title: 'bob' }],
  ignoring_users: []
}

describe('SimpleUsergroupEditor', () => {
  it('opens the group in ?for_usergroup= and links to the others', async () => {
    openAt('?node_id=7&for_usergroup=100')
    const fetch = mockApi({ '/api/simple_usergroup_editor': group })
    render(<SimpleUsergroupEditor />)
    expect(await screen.findByText('alice')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/simple_usergroup_editor?for_usergroup=100')
    expect(screen.getByText('Other Group').closest('a').getAttribute('href')).toBe('/title/Page?node_id=7&for_usergroup=101')
  })

  it('tells someone with no group to edit', async () => {
    mockApi({ '/api/simple_usergroup_editor': { success: 1, no_access: 1 } })
    const { container } = render(<SimpleUsergroupEditor />)
    await waitFor(() => expect(container.textContent).not.toContain('Loading'))
    expect(container.textContent).not.toBe('')
    expect(screen.queryByRole('button', { name: /update group/i })).toBeNull()
  })

  // #4412: add/remove drive the usergroups API (lookup -> adduser/removeuser)
  it('resolves usernames, calls removeuser/adduser, and updates the list and message', async () => {
    const fetch = mockApi({
      '/api/simple_usergroup_editor': group,
      '/api/nodes/lookup/user/carol': { node_id: 9, title: 'carol' },
      '/api/usergroups/100/action/removeuser': { group: {} },
      '/api/usergroups/100/action/adduser': { group: {} }
    })
    render(<SimpleUsergroupEditor />)
    await screen.findByText('alice')
    fireEvent.click(screen.getAllByRole('checkbox')[1]) // bob (node 6)
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'carol' } })
    fireEvent.click(screen.getByRole('button', { name: /update group/i }))

    expect(await screen.findByText(/Added: carol/)).toBeInTheDocument()
    const sent = (action) => JSON.parse(fetch.mock.calls.find((c) => c[0] === `/api/usergroups/100/action/${action}`)[1].body)
    expect(sent('removeuser')).toEqual([6])
    expect(sent('adduser')).toEqual([9])
    expect(screen.getByText('carol')).toBeInTheDocument()
    expect(screen.queryByText('bob')).toBeNull()
    expect(screen.getByText(/Removed: bob/)).toBeInTheDocument()
  })

  it('reports names nobody has without throwing', async () => {
    mockApi({ '/api/simple_usergroup_editor': group })
    render(<SimpleUsergroupEditor />)
    await screen.findByText('alice')
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'ghostuser' } })
    fireEvent.click(screen.getByRole('button', { name: /update group/i }))
    expect(await screen.findByText(/Not found: ghostuser/)).toBeInTheDocument()
  })
})
