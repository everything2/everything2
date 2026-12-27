import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Registry from './Registry'
import { answerDialog } from '../../test-utils'

// Registry drives three mutations against /api/registrations/:id/action/{submit,delete,admin_delete}.
// These lock the endpoint + payload for each, plus the guest gate.

const makeData = (o = {}) => ({
  registry: { node_id: 900, title: 'The Registry', input_style: 'text', author: { node_id: 1, title: 'admin' } },
  entries: [],
  user_entry: null,
  is_guest: false,
  is_admin: false,
  ...o,
})

describe('Registry interaction', () => {
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  it('shows the guest message (no form) for a guest', () => {
    render(<Registry data={makeData({ is_guest: true })} />)
    expect(document.querySelector('.registry__guest-message')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /^submit$/i })).toBeNull()
  })

  it('submits an entry to /action/submit and shows the success message', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: true, entries: [], user_entry: {}, message: 'Entry saved' }),
    })
    render(<Registry data={makeData()} />)
    fireEvent.change(screen.getByPlaceholderText(/enter your data/i), { target: { value: 'my entry' } })
    fireEvent.click(screen.getByRole('button', { name: /^submit$/i }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/registrations/900/action/submit', expect.objectContaining({ method: 'POST' }))
    )
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ data: 'my entry', comments: '', in_user_profile: false })
    await waitFor(() => expect(screen.getByText(/entry saved/i)).toBeInTheDocument())
  })

  it('removes the user\'s own entry (after confirm) via /action/delete', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: true, entries: [], message: 'Removed' }) })
    render(<Registry data={makeData({ user_entry: { data: 'mine', in_user_profile: false } })} />)
    fireEvent.click(screen.getByRole('button', { name: /remove my entry/i }))
    expect(screen.getByRole('dialog')).toHaveTextContent('Are you sure you want to remove your entry?')
    answerDialog('Cancel')
    expect(global.fetch).not.toHaveBeenCalled()

    fireEvent.click(screen.getByRole('button', { name: /remove my entry/i }))
    answerDialog('Remove')

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/registrations/900/action/delete', expect.objectContaining({ method: 'POST' }))
    )
    expect(await screen.findByText('Removed')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it('says why an entry could not be removed', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0, error: 'You have no entry here' }) })
    render(<Registry data={makeData({ user_entry: { data: 'mine', in_user_profile: false } })} />)
    fireEvent.click(screen.getByRole('button', { name: /remove my entry/i }))
    answerDialog('Remove')
    expect(await screen.findByText('You have no entry here')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /remove my entry/i })).toBeEnabled()
  })

  it('lets an admin delete another entry (after confirm) via /action/admin_delete', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: true, entries: [], message: 'Deleted' }) })
    render(
      <Registry
        data={makeData({ is_admin: true, entries: [{ user_id: 5, username: 'alice', data: 'x', in_user_profile: false }] })}
      />
    )
    fireEvent.click(screen.getByRole('button', { name: /delete entry for alice/i }))
    expect(screen.getByRole('dialog')).toHaveTextContent('Are you sure you want to delete the entry for alice?')
    answerDialog('Cancel')
    expect(global.fetch).not.toHaveBeenCalled()

    fireEvent.click(screen.getByRole('button', { name: /delete entry for alice/i }))
    answerDialog('Delete')

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/registrations/900/action/admin_delete', expect.objectContaining({ method: 'POST' }))
    )
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ user_id: 5 })
  })

  describe('editing the registry itself (#4945)', () => {
    const editable = makeData({ can_edit: 1 })
    editable.registry.doctext = 'When is your birthday?'

    it("offers Edit only to those who can", () => {
      const { unmount } = render(<Registry data={makeData({ can_edit: 0 })} />)
      expect(screen.queryByRole('button', { name: /^edit$/i })).toBeNull()
      unmount()
      render(<Registry data={editable} />)
      expect(screen.getByRole('button', { name: /^edit$/i })).toBeInTheDocument()
    })

    it("leaves the title to the page heading", () => {
      const { rerender } = render(<Registry data={editable} />)
      expect(screen.queryByText('The Registry')).toBeNull()
      rerender(<Registry data={{ ...editable, is_guest: true }} />)
      expect(screen.queryByText('The Registry')).toBeNull()
    })

    it('saves a new title and introduction via /action/update and shows them', async () => {
      global.fetch = jest.fn().mockResolvedValue({
        ok: true,
        json: async () => ({ success: 1, message: 'Registry updated', registry: { node_id: 900, title: 'Birthdays', doctext: 'The day only' } }),
      })
      const heading = jest.fn()
      window.addEventListener('e2:nodeTitleUpdate', heading)
      render(<Registry data={editable} />)
      fireEvent.click(screen.getByRole('button', { name: /^edit$/i }))
      expect(screen.getByLabelText(/introduction/i)).toHaveValue('When is your birthday?')
      fireEvent.change(screen.getByLabelText(/title/i), { target: { value: 'Birthdays' } })
      fireEvent.change(screen.getByLabelText(/introduction/i), { target: { value: 'The day only' } })
      fireEvent.click(screen.getByRole('button', { name: /^save$/i }))

      await waitFor(() => expect(screen.getByText('Registry updated')).toBeInTheDocument())
      expect(global.fetch.mock.calls[0][0]).toBe('/api/registrations/900/action/update')
      expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ title: 'Birthdays', doctext: 'The day only' })
      expect(screen.getByText('The day only')).toBeInTheDocument()
      expect(screen.queryByLabelText(/introduction/i)).toBeNull()
      expect(heading.mock.calls[0][0].detail).toEqual({ title: 'Birthdays' })
      window.removeEventListener('e2:nodeTitleUpdate', heading)
    })

    it('keeps the form open with the reason when it is refused', async () => {
      global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0, error: "A registry called 'Pets' already exists" }) })
      render(<Registry data={editable} />)
      fireEvent.click(screen.getByRole('button', { name: /^edit$/i }))
      fireEvent.change(screen.getByLabelText(/title/i), { target: { value: 'Pets' } })
      fireEvent.click(screen.getByRole('button', { name: /^save$/i }))
      await waitFor(() => expect(screen.getByText(/'Pets' already exists/)).toBeInTheDocument())
      expect(screen.getByLabelText(/title/i)).toHaveValue('Pets')
    })
  })
})
