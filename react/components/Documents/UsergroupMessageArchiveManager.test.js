import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import UsergroupMessageArchiveManager from './UsergroupMessageArchiveManager'

// Interaction coverage (#4479, Refs #4298): the archive on/off write moved to
// POST /api/usergroup_message_archive_manager/apply; the page is now pure-render.
describe('UsergroupMessageArchiveManager interaction (#4479)', () => {
  const data = {
    success: 1,
    archive_node_id: 900,
    usergroups: [
      { group_id: 11, group_title: 'edev', is_archiving: 0 },
      { group_id: 12, group_title: 'gods', is_archiving: 1 },
    ],
    num_archiving: 1,
    num_not_archiving: 1,
  }

  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  const page = '/api/usergroup_message_archive_manager'
  const show = async (answer = {}, status = data) => {
    const fetch = mockApi({ [page]: status, [`${page}/apply`]: answer })
    const view = render(<UsergroupMessageArchiveManager />)
    await screen.findByRole('button', { name: /^submit$/i })
    return { ...view, posted: () => JSON.parse(fetch.mock.calls.find(([url]) => url === `${page}/apply`)[1].body) }
  }

  it('shows each group and how many archive', async () => {
    const { container } = await show()
    expect(screen.getByText('edev').closest('tr').cells[2].textContent).toBe('not archiving')
    expect(screen.getByText('gods').closest('tr').cells[2].textContent).toBe('archiving')
    expect(container.querySelector('.ug-archive__stats').textContent).toBe('Stats:1 usergroup not archiving1 usergroup archiving')
    expect(container.querySelector('.ug-archive__changes')).toBeNull()
  })

  it('shows a refusal instead of the form', async () => {
    mockApi({ [page]: { success: 0, error: 'This tool is restricted to administrators.' } })
    render(<UsergroupMessageArchiveManager />)
    expect(await screen.findByText('This tool is restricted to administrators.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('only posts changes where the checkbox is ticked AND an action is chosen', async () => {
    const { posted } = await show({
    success: 1,
    changes: [{ group_id: 11, group_title: 'edev', action: 'enabled' }],
    usergroups: [
      { group_id: 11, group_title: 'edev', is_archiving: 1 },
      { group_id: 12, group_title: 'gods', is_archiving: 1 },
    ],
    num_archiving: 2,
    num_not_archiving: 0,
    })

    // edev: tick the checkbox + choose "start archiving" (2)
    fireEvent.click(document.querySelector('input[name="umam_sure_id_11"]'))
    fireEvent.change(document.querySelector('select[name="umam_what_id_11"]'), { target: { value: '2' } })
    // gods: choose an action but DON'T tick the checkbox -> must be excluded
    fireEvent.change(document.querySelector('select[name="umam_what_id_12"]'), { target: { value: '1' } })

    fireEvent.click(screen.getByRole('button', { name: /^submit$/i }))

    // re-renders the applied changes from the response
    await waitFor(() => expect(screen.getByText(/Enabled auto-archive for/i)).toBeInTheDocument())
    expect(screen.getByText('2 usergroups archiving')).toBeInTheDocument()
    // only edev (checked + action 2); gods excluded (unchecked)
    expect(posted()).toEqual({ changes: [{ group_id: 11, action: '2' }] })
  })

  it('surfaces a 200 + {success:0} reject as an error', async () => {
    await show({ success: 0, error: 'nope' })
    fireEvent.click(document.querySelector('input[name="umam_sure_id_11"]'))
    fireEvent.change(document.querySelector('select[name="umam_what_id_11"]'), { target: { value: '2' } })
    fireEvent.click(screen.getByRole('button', { name: /^submit$/i }))
    await waitFor(() => expect(screen.getByText('nope')).toBeInTheDocument())
  })

  it('an archive node id of 0 prints nothing (#4774)', async () => {
    const shown = async (archive_node_id) => {
      const { container, unmount } = await show({}, { ...data, archive_node_id })
      const text = container.textContent
      unmount()
      return text
    }
    expect(await shown(0)).toBe(await shown(null))
  })
})
