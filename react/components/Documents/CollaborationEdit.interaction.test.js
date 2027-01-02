import React from 'react'
import { act, render, screen, fireEvent, waitFor } from '@testing-library/react'
import CollaborationEdit from './CollaborationEdit'

// CollaborationEdit drives five collab-scoped mutations against
// /api/collaborations/:id/action/{save,removemember,unlock,delete} (+ addmember via search).
// These lock the endpoint + payload for the ones that don't depend on the rich editor; the
// doctext save is exercised in HTML mode (localStorage) so it doesn't hang on TipTap readiness.

const makeData = (o = {}) => ({
  collaboration: { node_id: 800, title: 'Team Doc', public: 0 },
  members: [{ node_id: 11, title: 'alice', type: 'user' }],
  can_manage_members: true,
  ...o,
})

// The form takes the lock when it opens; every other request succeeds. `sent(action)` is the body of the last one.
const lock = { success: 1, doctext: 'hello world', public: 0 }
const open = async (locked = lock) => {
  global.fetch = jest.fn((url) => Promise.resolve({ ok: true, json: async () => (url.endsWith('/lock') ? locked : { success: true }) }))
  await act(async () => { render(<CollaborationEdit user={{ admin: true }} data={makeData()} />) })
}
const sent = (action) => JSON.parse(global.fetch.mock.calls.filter(([url]) => url.endsWith(`/${action}`)).pop()[1].body)

describe('CollaborationEdit interaction', () => {
  beforeEach(() => {
    // force HTML editor mode so save() doesn't depend on the rich (TipTap) editor being ready
    try { window.localStorage.setItem('e2_editor_mode', 'html') } catch (e) { /* ignore */ }
  })
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
    try { window.localStorage.clear() } catch (e) { /* ignore */ }
  })

  it('renders nothing without data', () => {
    const { container } = render(<CollaborationEdit user={{ admin: true }} data={null} />)
    expect(container).toBeEmptyDOMElement()
  })

  it('takes the lock, and edits the text that comes with it', async () => {
    await open({ ...lock, doctext: 'saved a moment ago', public: 1 })
    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/lock', expect.objectContaining({ method: 'POST' }))
    expect(screen.getByDisplayValue('saved a moment ago')).toBeInTheDocument()
    expect(screen.getByRole('checkbox')).toBeChecked()
  })

  it("isn't a form when someone else has the lock", async () => {
    await open({ success: 0, error: 'Locked by alice' })
    expect(screen.getByRole('alert')).toHaveTextContent('Locked by alice')
    expect(screen.getByRole('link', { name: 'Back to Team Doc' })).toHaveAttribute('href', '/node/800')
    expect(screen.queryByRole('button', { name: /save changes/i })).toBeNull()
  })

  it('saves content + the public flag to /action/save', async () => {
    await open()
    fireEvent.click(screen.getByRole('checkbox')) // toggle public on
    fireEvent.click(screen.getByRole('button', { name: /save changes/i }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/save', expect.objectContaining({ method: 'POST' }))
    )
    expect(sent('save')).toEqual({ doctext: 'hello world', public: 1 })
    await waitFor(() => expect(screen.getByText(/saved successfully/i)).toBeInTheDocument())
  })

  it('removes a member via /action/removemember', async () => {
    await open()
    fireEvent.click(screen.getByTitle(/^Remove /))
    expect(global.fetch).not.toHaveBeenCalledWith('/api/collaborations/800/action/removemember', expect.anything())
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/removemember', expect.objectContaining({ method: 'POST' }))
    )
    expect(sent('removemember')).toEqual({ node_id: 11 })
  })

  it('unlocks via /action/unlock', async () => {
    await open()
    fireEvent.click(screen.getByRole('button', { name: /unlock/i }))
    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/unlock', expect.objectContaining({ method: 'POST' }))
    )
  })

  it('asks before unlocking when there are unsaved changes, and not once they are saved', async () => {
    await open()
    const asked = () => global.fetch.mock.calls.filter(([url]) => url.endsWith('/unlock')).length
    fireEvent.change(screen.getByDisplayValue('hello world'), { target: { value: 'hello again' } })
    fireEvent.click(screen.getByRole('button', { name: 'unlock' }))
    expect(screen.getByRole('dialog', { name: 'Unlock without saving' })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(asked()).toBe(0)

    fireEvent.click(screen.getByRole('button', { name: /save changes/i }))
    await waitFor(() => expect(screen.getByText(/saved successfully/i)).toBeInTheDocument())
    fireEvent.click(screen.getByRole('button', { name: 'unlock' }))
    await waitFor(() => expect(asked()).toBe(1))
  })

  it('unlocks without saving when told to', async () => {
    await open()
    fireEvent.click(screen.getByRole('checkbox'))
    fireEvent.click(screen.getByRole('button', { name: 'unlock' }))
    fireEvent.click(screen.getByRole('button', { name: 'Unlock anyway' }))
    await waitFor(() => expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/unlock', expect.anything()))
  })

  it('deletes through the confirm modal via /action/delete (admin)', async () => {
    await open()
    // header trigger is lowercase "delete"; the modal's confirm button is "Delete"
    fireEvent.click(screen.getByRole('button', { name: 'delete' }))
    fireEvent.click(screen.getByRole('button', { name: 'Delete' }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/collaborations/800/action/delete', expect.objectContaining({ method: 'POST' }))
    )
  })
})
