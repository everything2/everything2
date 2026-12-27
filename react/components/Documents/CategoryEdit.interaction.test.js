import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import CategoryEdit from './CategoryEdit'
import { answerDialog } from '../../test-utils'

// CategoryEdit's category-specific mutations: member removal (/api/category/remove_member) and
// the meta/settings save (/api/category/update_meta). The doctext save (/api/category/update) is
// the same rich-editor save pattern covered by CollaborationEdit, so it's not duplicated here.

const makeData = (o = {}) => ({
  category: {
    node_id: 950,
    title: 'My Category',
    description: '',
    author: { node_id: 2, title: 'owner' },
    author_id: 2,
    is_public: true,
  },
  viewer: { node_id: 2, is_admin: true },
  members: [{ node_id: 11, title: 'a sub-node', type: 'e2node' }],
  can_edit_meta: true,
  can_manage_members: true,
  guest_user_id: 3,
  ...o,
})

describe('CategoryEdit interaction', () => {
  beforeEach(() => {
    try { window.localStorage.setItem('e2_editor_mode', 'html') } catch (e) { /* ignore */ }
  })
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
    try { window.localStorage.clear() } catch (e) { /* ignore */ }
  })

  it('removes a member (after confirm) via /api/category/remove_member', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: true }) })
    render(<CategoryEdit data={makeData()} />)
    const remove = () => fireEvent.click(document.querySelector('.category-edit__member-remove'))
    remove()
    expect(screen.getByRole('dialog')).toHaveTextContent('Remove "a sub-node" from this category?')
    answerDialog('Cancel')
    expect(global.fetch).not.toHaveBeenCalled()

    remove()
    answerDialog('Remove')
    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/category/remove_member', expect.objectContaining({ method: 'POST' }))
    )
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ node_id: 950, member_id: 11 })
    // removed from the list
    await waitFor(() => expect(screen.queryByText('a sub-node')).toBeNull())
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it('says why a member could not be removed, and keeps it', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0, error: 'Not yours to edit' }) })
    render(<CategoryEdit data={makeData()} />)
    fireEvent.click(document.querySelector('.category-edit__member-remove'))
    answerDialog('Remove')
    expect(await screen.findByText('Not yours to edit')).toBeInTheDocument()
    expect(screen.getByText('a sub-node')).toBeInTheDocument()
  })

  describe('Cancel', () => {
    const cancel = () => fireEvent.click(document.querySelector('.category-edit__cancel-btn'))
    beforeEach(() => { window.location = { href: 'here' } })

    it('leaves straight away when nothing changed', () => {
      render(<CategoryEdit data={makeData()} />)
      cancel()
      expect(screen.queryByRole('dialog')).toBeNull()
      expect(window.location.href).toBe('/node/950')
    })

    it('asks first when something did, and keeps the edits unless told to discard them', () => {
      render(<CategoryEdit data={makeData()} />)
      fireEvent.change(screen.getByDisplayValue('My Category'), { target: { value: 'Half a tit' } })
      cancel()
      expect(screen.getByRole('dialog')).toHaveTextContent('You have unsaved changes. Are you sure you want to cancel?')
      answerDialog('Keep Editing')
      expect(window.location.href).toBe('here')
      expect(screen.getByDisplayValue('Half a tit')).toBeInTheDocument()

      cancel()
      answerDialog('Discard Changes')
      expect(window.location.href).toBe('/node/950')
    })
  })

  it('saves category meta via /api/category/update_meta (public -> author_user is the guest id)', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: true }) })
    render(<CategoryEdit data={makeData()} />)

    // a title edit flips hasMetaChanges and enables the settings save
    fireEvent.change(screen.getByDisplayValue('My Category'), { target: { value: 'Renamed Category' } })
    fireEvent.click(screen.getByRole('button', { name: /save settings/i }))

    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/category/update_meta', expect.objectContaining({ method: 'POST' }))
    )
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({
      node_id: 950,
      title: 'Renamed Category',
      author_user: 3, // public category -> owned by the guest/system user
    })
    await waitFor(() => expect(screen.getByText(/settings saved/i)).toBeInTheDocument())
  })

  it('after a title save, updates the page header in place and keeps unsaved description edits (#4742)', async () => {
    jest.useFakeTimers()
    const errors = []
    jest.spyOn(console, 'error').mockImplementation((...a) => errors.push(a.join(' ')))
    const events = []
    const onTitle = (e) => events.push(e.detail)
    window.addEventListener('e2:nodeTitleUpdate', onTitle)
    // the server reports the title as it saved it (cleaned)
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1, title: 'Renamed Category' }) })

    try {
      render(<CategoryEdit data={makeData()} />)
      fireEvent.change(screen.getByDisplayValue('My Category'), { target: { value: '  Renamed Category ' } })
      fireEvent.click(screen.getByRole('button', { name: /save settings/i }))
      await waitFor(() => expect(screen.getByText(/settings saved/i)).toBeInTheDocument())

      // the description is edited straight after, before it's saved
      const description = document.querySelector('.category-edit__html-textarea')
      fireEvent.change(description, { target: { value: '<p>Half-written description</p>' } })
      jest.advanceTimersByTime(3000)

      expect(events).toEqual([{ title: 'Renamed Category' }])
      expect(screen.getByDisplayValue('Renamed Category')).toBeInTheDocument()
      expect(document.querySelector('.category-edit__html-textarea').value).toBe('<p>Half-written description</p>')
      // jsdom reports any attempt to navigate away as a "not implemented" error
      expect(errors.filter((x) => /navigation/i.test(x))).toEqual([])
    } finally {
      window.removeEventListener('e2:nodeTitleUpdate', onTitle)
      jest.useRealTimers()
    }
  })
})
