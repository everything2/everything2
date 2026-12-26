import React from 'react'
import { render, screen, fireEvent, waitFor, within, act } from '@testing-library/react'
import Modal from 'react-modal'
import Usergroup from './Usergroup'
import fixture from '../../__fixtures__/pagestate/usergroup.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Usergroup (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Usergroup data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Usergroup data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Leaving, changing the owner, the weblog setting, the description and members (#4779)
describe('Usergroup actions', () => {
  const ann = { node_id: 11, title: 'ann', type: 'user', flags: '', is_owner: 1, is_current: 0 }
  const bob = { node_id: 12, title: 'bob', type: 'user', flags: '', is_owner: 0, is_current: 1 }
  const cat = { node_id: 13, title: 'cat', type: 'user', flags: '', is_owner: 0, is_current: 0 }
  const member = { node_id: 12, title: 'bob', is_guest: 0, is_editor: 0, is_admin: 0 }
  const admin = { ...member, is_editor: 1, is_admin: 1 }
  const page = (o = {}) => render(
    <Usergroup
      e2={fixture}
      data={{
        ...fixture.contentData,
        usergroup: { ...fixture.contentData.usergroup, node_id: 900, title: 'Tea Club', doctext: 'We drink tea', group: [ann, bob], owner: { node_id: 11, title: 'ann', type: 'user' } },
        user: member,
        is_in_group: 1,
        ...o,
      }}
    />
  )
  const answer = (body, status = 200) => () => Promise.resolve({ ok: status === 200, status, json: async () => body })
  const cutOff = () => Promise.reject(new Error('offline'))
  const server = (...answers) => {
    global.fetch = jest.fn()
    answers.forEach((a) => global.fetch.mockImplementationOnce(a))
  }
  const requests = () => global.fetch.mock.calls.map(([url, o]) => [o.method, url, ...(o.body ? [JSON.parse(o.body)] : [])])
  const click = (name) => fireEvent.click(screen.getByRole('button', { name }))
  const type = (placeholder, value) => fireEvent.change(screen.getByPlaceholderText(placeholder), { target: { value } })

  const { location } = window
  beforeAll(() => {
    Modal.setAppElement(document.createElement('div'))
    // Browsers have form.fieldname; jsdom only has form.elements.fieldname
    ;['new_leader', 'ify_display'].forEach((name) => Object.defineProperty(HTMLFormElement.prototype, name, {
      configurable: true,
      get() { return this.elements.namedItem(name) },
    }))
  })
  afterAll(() => {
    delete HTMLFormElement.prototype.new_leader
    delete HTMLFormElement.prototype.ify_display
  })
  beforeEach(() => {
    jest.useFakeTimers()
    Object.defineProperty(window, 'location', { value: { ...location, reload: jest.fn() }, writable: true, configurable: true })
  })
  afterEach(() => {
    jest.useRealTimers()
    jest.restoreAllMocks()
    delete global.fetch
    localStorage.clear()
    Object.defineProperty(window, 'location', { value: location, writable: true, configurable: true })
  })

  describe('leaving', () => {
    const leave = [['POST', '/api/usergroups/900/action/leave']]
    const confirmLeave = () => {
      click('Leave Group')
      fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Leave Group' }))
    }

    it('asks first, and does nothing when cancelled', () => {
      server()
      page()
      click('Leave Group')
      const dialog = within(screen.getByRole('dialog'))
      expect(dialog.getByText(/Are you sure you want to leave Tea Club\?/)).toBeInTheDocument()
      fireEvent.click(dialog.getByRole('button', { name: 'Cancel' }))
      expect(screen.queryByRole('dialog')).toBeNull()
      expect(global.fetch).not.toHaveBeenCalled()
    })

    it('leaves, says so and reloads', async () => {
      server(answer({ success: 1, message: 'You have left Tea Club' }))
      page()
      confirmLeave()
      expect(await screen.findByText('You have left Tea Club')).toBeInTheDocument()
      expect(requests()).toEqual(leave)
      expect(screen.queryByRole('dialog')).toBeNull()
      act(() => { jest.advanceTimersByTime(1000) })
      expect(window.location.reload).toHaveBeenCalledTimes(1)
    })

    it.each([
      ["the server's reason", answer({ success: 0, error: 'You are not a member of this group' }, 400), 'You are not a member of this group'],
      ['a network failure', cutOff, 'An error occurred: offline'],
    ])('shows %s, stays on the page and can try again', async (_, failure, message) => {
      server(failure, answer({ success: 1, message: 'You have left Tea Club' }))
      page()
      confirmLeave()
      expect(await screen.findByText(message)).toBeInTheDocument()
      act(() => { jest.advanceTimersByTime(5000) })
      expect(window.location.reload).not.toHaveBeenCalled()
      confirmLeave()
      expect(await screen.findByText('You have left Tea Club')).toBeInTheDocument()
      expect(requests()).toEqual([...leave, ...leave])
    })

    it('is only for members', () => {
      page({ is_in_group: 0 })
      expect(screen.queryByRole('button', { name: 'Leave Group' })).toBeNull()
    })
  })

  describe('changing the owner', () => {
    const lookup = ['GET', '/api/users/lookup?username=bob']
    const found = answer({ success: 1, user_id: 12, username: 'bob' })
    const transferred = answer({
      success: 1,
      message: 'Ownership transferred to bob',
      group: [{ ...ann, is_owner: 0 }, { ...bob, is_owner: 1 }],
    })
    const setOwner = (name) => { type('Username', name); click('Set Owner') }
    const ownerLine = () => screen.getByText('Owner:').parentElement

    it('looks the new owner up, hands the group over and shows it', async () => {
      server(found, transferred)
      page({ user: admin })
      expect(ownerLine()).toHaveTextContent('Owner: ann')
      setOwner(' bob ')
      expect(await screen.findByText('Ownership transferred to bob')).toBeInTheDocument()
      expect(requests()).toEqual([lookup, ['POST', '/api/usergroups/900/action/transfer_ownership', { new_owner_id: 12 }]])
      expect(ownerLine()).toHaveTextContent('Owner: bob')
      expect(screen.getByPlaceholderText('Username')).toHaveValue('')
    })

    it("stops when there's no such user", async () => {
      server(answer({ success: 0, error: "User 'bob' not found" }))
      page({ user: admin })
      setOwner('bob')
      expect(await screen.findByText("User 'bob' not found")).toBeInTheDocument()
      expect(requests()).toEqual([lookup])
    })

    it.each([
      ["the server's reason", answer({ success: 0, error: 'New owner must be a member of the group' }), 'New owner must be a member of the group'],
      ['a network failure', cutOff, 'An error occurred: offline'],
    ])('shows %s, keeps the owner and can try again', async (_, failure, message) => {
      server(found, failure, found, transferred)
      page({ user: admin })
      setOwner('bob')
      expect(await screen.findByText(message)).toBeInTheDocument()
      expect(ownerLine()).toHaveTextContent('Owner: ann')
      expect(screen.getByPlaceholderText('Username')).toHaveValue('bob')
      click('Set Owner')
      expect(await screen.findByText('Ownership transferred to bob')).toBeInTheDocument()
    })

    it('wants a name', () => {
      server()
      page({ user: admin })
      setOwner('  ')
      expect(screen.getByText('Please enter a username')).toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'Set Owner' })).toBeEnabled()
      expect(global.fetch).not.toHaveBeenCalled()
    })
  })

  describe('weblog setting', () => {
    const url = '/api/usergroups/900/action/weblogify'
    const set = (name) => answer({ success: 1, message: `Weblog display set to '${name}' for Tea Club`, ify_display: name })
    const setting = () => screen.getByText(/^Weblog ify:/)

    it('adds one', async () => {
      server(set('Teaify'))
      page({ user: admin })
      type('e.g. Edevify', ' Teaify ')
      click('Add')
      expect(await screen.findByText("Weblog display set to 'Teaify' for Tea Club")).toBeInTheDocument()
      expect(requests()).toEqual([['POST', url, { ify_display: 'Teaify' }]])
      expect(setting()).toHaveTextContent('Weblog ify: Teaify')
    })

    it('changes one, or leaves it alone', async () => {
      server(set('Brewify'))
      page({ user: admin, weblog_setting: 'Teaify' })
      fireEvent.click(within(setting()).getByRole('button', { name: 'Edit' }))
      expect(screen.getByPlaceholderText('e.g. Edevify')).toHaveValue('Teaify')
      click('Cancel')
      expect(setting()).toHaveTextContent('Teaify')
      expect(global.fetch).not.toHaveBeenCalled()

      fireEvent.click(within(setting()).getByRole('button', { name: 'Edit' }))
      type('e.g. Edevify', 'Brewify')
      click('Update')
      await waitFor(() => expect(setting()).toHaveTextContent('Brewify'))
      expect(requests()).toEqual([['POST', url, { ify_display: 'Brewify' }]])
    })

    it('wants a display name', () => {
      server()
      page({ user: admin })
      click('Add')
      expect(screen.getByText('Please enter a display name')).toBeInTheDocument()
      expect(global.fetch).not.toHaveBeenCalled()
    })

    it.each([
      ["the server's reason", answer({ success: 0, error: 'Webloggables setting not found' }), 'Webloggables setting not found'],
      ['a network failure', cutOff, 'An error occurred: offline'],
    ])('shows %s when adding and can try again', async (_, failure, message) => {
      server(failure, set('Teaify'))
      page({ user: admin })
      type('e.g. Edevify', 'Teaify')
      click('Add')
      expect(await screen.findByText(message)).toBeInTheDocument()
      click('Add')
      await waitFor(() => expect(setting()).toHaveTextContent('Teaify'))
    })

    it('removes one only once confirmed', async () => {
      const confirm = jest.spyOn(window, 'confirm').mockReturnValueOnce(false).mockReturnValueOnce(true)
      server(answer({ success: 1, message: 'Weblog ify setting removed from Tea Club' }))
      page({ user: admin, weblog_setting: 'Teaify' })
      click('Remove')
      expect(confirm).toHaveBeenCalledWith(expect.stringMatching(/remove the weblog ify setting/))
      expect(global.fetch).not.toHaveBeenCalled()
      click('Remove')
      expect(await screen.findByText('Weblog ify setting removed from Tea Club')).toBeInTheDocument()
      expect(requests()).toEqual([['DELETE', url]])
      expect(screen.getByText('Add weblog ify:')).toBeInTheDocument()
    })

    it.each([
      ["the server's reason", answer({ success: 0, error: 'Only admins can modify weblog settings' }, 403), 'Only admins can modify weblog settings'],
      ['a network failure', cutOff, 'An error occurred: offline'],
    ])('shows %s when removing and keeps the setting', async (_, failure, message) => {
      jest.spyOn(window, 'confirm').mockReturnValue(true)
      server(failure)
      page({ user: admin, weblog_setting: 'Teaify' })
      click('Remove')
      expect(await screen.findByText(message)).toBeInTheDocument()
      expect(setting()).toHaveTextContent('Teaify')
      expect(screen.getByRole('button', { name: 'Remove' })).toBeEnabled()
    })
  })

  describe('description', () => {
    // Reading in the editor the first time is slow on a busy machine; don't let findBy wait for it
    beforeAll(() => import('../UsergroupDescriptionEditor'), 30000)

    const open = async () => {
      localStorage.setItem('e2_editor_mode', 'html')
      page({ can_edit_members: 1 })
      click('Edit')
      fireEvent.change(await screen.findByLabelText('Description content (HTML)'), { target: { value: 'We drink coffee' } })
      click('Save Description')
    }

    it('saves it and shows it', async () => {
      server(answer({ success: 1, doctext: 'We drink coffee' }))
      await open()
      expect(await screen.findByText('Description updated successfully')).toBeInTheDocument()
      expect(requests()).toEqual([['POST', '/api/usergroups/900/action/description', { doctext: 'We drink coffee' }]])
      expect(screen.getByText('We drink coffee')).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'Save Description' })).toBeNull()
    })

    it("shows the server's reason and stays open", async () => {
      server(answer({ success: 0, error: 'Permission denied' }, 403))
      await open()
      expect(await screen.findByText('Permission denied')).toBeInTheDocument()
      expect(screen.getByLabelText('Description content (HTML)')).toHaveValue('We drink coffee')
      expect(screen.getByRole('button', { name: 'Save Description' })).toBeEnabled()
    })
  })

  it('updates the page when a member is added or removed', async () => {
    server(
      answer({ success: 1, results: [{ node_id: 13, title: 'cat', type: 'user' }], count: 1 }),
      answer({ group: [ann, bob, cat] }),
      answer({ group: [ann, cat] }),
    )
    page({ can_edit_members: 1 })
    const heading = () => screen.getByRole('heading', { name: /^Members/ })
    const list = () => heading().closest('.usergroup-card')
    expect(heading()).toHaveTextContent('Members (2)')
    click('Manage')
    type('Search for users or usergroups...', 'cat')
    fireEvent.click(await screen.findByText('cat'))
    await waitFor(() => expect(heading()).toHaveTextContent('Members (3)'))
    expect(list()).toHaveTextContent('ann, bob, cat')

    fireEvent.click(screen.getAllByTitle('Remove member')[0])
    await waitFor(() => expect(list()).toHaveTextContent('ann, cat'))
    expect(requests().slice(1)).toEqual([
      ['POST', '/api/usergroups/900/action/adduser', [13]],
      ['POST', '/api/usergroups/900/action/removeuser', [12]],
    ])
  })

  // Move the first member below the second
  const swap = () => {
    const [first, second] = document.querySelectorAll('[draggable="true"]')
    const dataTransfer = { setData: jest.fn() }
    fireEvent.dragStart(first, { dataTransfer })
    fireEvent.dragOver(second, { dataTransfer })
    fireEvent.drop(second, { dataTransfer })
    fireEvent.dragEnd(first)
  }
  const membersCard = () => screen.getByRole('heading', { name: /^Members/ }).closest('.usergroup-card')

  it('keeps an unsaved order, and says what happened, when a member is added', async () => {
    server(
      answer({ success: 1, results: [{ node_id: 13, title: 'cat', type: 'user' }], count: 1 }),
      answer({ group: [ann, bob, cat] }),
      answer({ success: 1, group: [bob, ann, cat] }),
    )
    page({ can_edit_members: 1 })
    click('Manage')
    swap()
    type('Search for users or usergroups...', 'cat')
    fireEvent.click(await screen.findByText('cat'))
    expect(await screen.findByText('Added cat')).toBeInTheDocument()

    click('Save Order')
    expect(await screen.findByText('Order saved')).toBeInTheDocument()
    expect(requests()[2]).toEqual(['POST', '/api/usergroups/900/action/reorder', [12, 11, 13]])
    expect(membersCard()).toHaveTextContent('bob, ann, cat') // and the page follows
  })

  it('shows the new owner on the page after a transfer in the member editor', async () => {
    server(answer({ success: 1, message: 'Ownership transferred to bob', group: [{ ...ann, is_owner: 0 }, { ...bob, is_owner: 1 }] }))
    page({ can_edit_members: 1, user: { ...admin, node_id: 11, title: 'ann' } })
    const owner = () => screen.getByText('Owner:').parentElement
    expect(owner()).toHaveTextContent('Owner: ann')
    click('Manage')
    fireEvent.click(screen.getByTitle('Transfer ownership to another member'))
    fireEvent.click(within(screen.getByRole('heading', { name: 'Transfer Ownership' }).parentElement.parentElement).getByText('bob'))
    expect(await screen.findByText('Ownership transferred to bob')).toBeInTheDocument()
    expect(owner()).toHaveTextContent('Owner: bob')
  })

  it("offers the owner form only to those the API lets change it", () => {
    const editor = { ...member, is_editor: 1 }
    const { unmount } = page({ user: editor })
    expect(screen.queryByRole('button', { name: 'Set Owner' })).toBeNull()
    unmount()
    page({ user: { ...editor, node_id: 11, title: 'ann' } })
    expect(screen.getByRole('button', { name: 'Set Owner' })).toBeInTheDocument()
  })

  it('gives plain members none of the tools', () => {
    page()
    expect(screen.queryByText(/Admin Tools/)).toBeNull()
    expect(screen.queryByRole('button', { name: 'Set Owner' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Edit' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Manage' })).toBeNull()
  })
})
