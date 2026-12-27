import React from 'react'
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import AltarOfSacrifice from './AltarOfSacrifice'

const editor = { node_id: 9, title: 'genericeditor', editor: true }

// GET /api/admin/writeups_by lists the writeups; removal goes to POST /api/admin/remove_writeups
// (Everything::API::admin).
describe('AltarOfSacrifice removal', () => {
  const Modal = require('react-modal')
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const removed = (ids) => reply({ success: 1, removed: ids, removed_count: ids.length, skipped: [] })
  let remove

  const select = (o = {}) => ({
    success: 1,
    author: { node_id: 42, title: 'spammer' },
    writeups: [
      { node_id: 101, title: 'Coffee (idea)' },
      { node_id: 102, title: 'Tea (thing)' },
      { node_id: 103, title: 'Milk (person)' },
    ],
    total: 3,
    page: 1,
    per_page: 100,
    total_pages: 1,
    ...o,
  })
  // The page for ?author=, once it has loaded; later is the list as asked for again
  const show = async (answer = select(), search = '?author=spammer', later = answer) => {
    openAt(search)
    const answers = [answer, later]
    const lookup = mockApi({ '/api/admin/writeups_by': () => answers.shift() })
    global.fetch = jest.fn((url, opts) => (opts?.method === 'POST' ? remove(url, opts) : lookup(url, opts)))
    const view = render(<AltarOfSacrifice user={editor} />)
    await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
    return { ...view, lookup }
  }
  const axe = () => screen.getByRole('button', { name: 'Let the axe fall' })
  const boxFor = (title) => within(screen.getByRole('row', { name: new RegExp(title) })).getByRole('checkbox')
  const giveReason = (value) => fireEvent.change(screen.getByLabelText(/reason for removal/i), { target: { value } })
  const confirmBox = () => screen.getByRole('dialog', { name: 'Confirm Removal' })
  const confirm = () => fireEvent.click(within(confirmBox()).getByRole('button', { name: 'Let the axe fall' }))

  beforeAll(() => Modal.setAppElement(document.createElement('div')))
  beforeEach(() => { remove = jest.fn() })
  afterEach(() => { delete global.fetch; openAt() })

  it('turns away anyone who is not an editor, asking for nothing', () => {
    openAt('?author=spammer')
    global.fetch = jest.fn()
    render(<AltarOfSacrifice user={{ editor: false }} />)
    expect(global.fetch).not.toHaveBeenCalled()
    expect(screen.getByText('This tool is for editors only.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('starts with the form, and nothing looked up', async () => {
    const { lookup } = await show(select(), '')
    expect(screen.getByLabelText(/user name/i)).toBeInTheDocument()
    expect(lookup).not.toHaveBeenCalled()
  })

  it('opens the page in the address, and links to the others by the same author', async () => {
    const { lookup, container } = await show(select({ total: 250, page: 2, total_pages: 3 }), '?author=spammer&page=2')
    expect(lookup.mock.calls[0][0]).toBe('/api/admin/writeups_by?author=spammer&page=2')
    expect(container.querySelector('.altar__user-title').textContent).toBe("spammer's writeups: page 2")
    const links = [...container.querySelectorAll('.altar__pagination a')].map((a) => a.getAttribute('href'))
    expect(links).toEqual([1, 1, 3, 3].map((p) => `/title/Page?author=spammer&page=${p}`))
  })

  it('looks a user up by name with a GET form, and shows why a lookup failed', async () => {
    const { lookup } = await show({ success: 0, error: 'nobody is not a user.' }, '?author=nobody')
    expect(lookup.mock.calls[0][0]).toBe('/api/admin/writeups_by?author=nobody')
    expect(screen.getByText('nobody is not a user.')).toBeInTheDocument()
    const box = screen.getByLabelText(/user name/i)
    expect(box).toHaveAttribute('name', 'author')
    expect(box.form.method).toBe('get')
  })

  it('says so when the user has no writeups', async () => {
    await show(select({ writeups: [], total: 0, total_pages: 0 }))
    expect(screen.getByText(/has no writeups/)).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'spammer' })).toHaveAttribute('href', '/node/42')
  })

  it('sends the writeups left ticked, with the reason, then shows the ones that are left', async () => {
    remove.mockResolvedValue(removed([101, 103]))
    const { lookup } = await show(select(), undefined, select({ writeups: [{ node_id: 102, title: 'Tea (thing)' }], total: 1 }))
    fireEvent.click(boxFor('Tea'))
    expect(screen.getByText(/2 selected for removal/)).toBeInTheDocument()
    giveReason('  copied from elsewhere ')
    fireEvent.click(axe())

    expect(within(confirmBox()).getByText(/return 2 writeups to draft status/)).toBeInTheDocument()
    expect(remove).not.toHaveBeenCalled()
    confirm()

    expect(await screen.findByText(/Showing 1 of 1 total writeups/)).toBeInTheDocument()
    expect(screen.queryByText('Coffee (idea)')).toBeNull()
    expect(boxFor('Tea')).toBeChecked()
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(lookup).toHaveBeenCalledTimes(2)
    expect(remove).toHaveBeenCalledTimes(1)
    const [url, opts] = remove.mock.calls[0]
    expect(url).toBe('/api/admin/remove_writeups')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ writeup_ids: [101, 103], reason: 'copied from elsewhere' })

    // The next removal needs a reason of its own
    fireEvent.click(axe())
    expect(screen.getByText('A removal reason is required.')).toBeInTheDocument()
    expect(screen.queryByRole('dialog')).toBeNull()
  })

  it('sends the author instead of a list when removing everything across pages', async () => {
    remove.mockResolvedValue(removed([101, 102, 103]))
    await show(select({ total: 250, total_pages: 3 }), undefined, select({ writeups: [], total: 0, total_pages: 0 }))
    fireEvent.click(screen.getByLabelText(/remove all 250 of spammer's writeups/i))
    expect(screen.getByText(/250 selected for removal/)).toBeInTheDocument()
    giveReason('spam')
    fireEvent.click(axe())
    expect(within(confirmBox()).getByText(/return 250 writeups to draft status/)).toBeInTheDocument()
    confirm()

    expect(await screen.findByText(/has no writeups/)).toBeInTheDocument()
    expect(JSON.parse(remove.mock.calls[0][1].body)).toEqual({ author_id: 42, reason: 'spam' })
  })

  it('names the ones that could not be removed, and drops the rest from the list', async () => {
    remove.mockResolvedValue(reply({
      success: 1, removed: [101, 103], removed_count: 2, skipped: [{ node_id: 102, reason: 'Permission denied' }],
    }))
    const { lookup } = await show()
    giveReason('spam')
    fireEvent.click(axe())
    confirm()

    expect(await screen.findByText('Removed 2. Not removed: Tea (thing) (Permission denied)')).toBeInTheDocument()
    expect(lookup).toHaveBeenCalledTimes(1)
    expect(screen.getByText(/Showing 1 of 1 total writeups/)).toBeInTheDocument()
    expect(screen.queryByText('Coffee (idea)')).toBeNull()
    expect(boxFor('Tea')).toBeInTheDocument()
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    expect(axe()).toBeDisabled()
  })

  it('needs a reason before it will ask for confirmation', async () => {
    await show()
    giveReason('   ')
    fireEvent.click(axe())
    expect(screen.getByText('A removal reason is required.')).toBeInTheDocument()
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(remove).not.toHaveBeenCalled()
  })

  it('has nothing to do with every writeup spared; Select All arms it again', async () => {
    await show()
    fireEvent.click(screen.getByRole('button', { name: 'Select None' }))
    expect(screen.getByText(/0 selected for removal/)).toBeInTheDocument()
    expect(axe()).toBeDisabled()
    fireEvent.click(screen.getByRole('button', { name: 'Select All' }))
    expect(screen.getByText(/3 selected for removal/)).toBeInTheDocument()
    expect(axe()).toBeEnabled()
  })

  it('removes nothing when the confirmation is cancelled', async () => {
    await show()
    giveReason('spam')
    fireEvent.click(axe())
    fireEvent.click(within(confirmBox()).getByRole('button', { name: 'Cancel' }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    expect(remove).not.toHaveBeenCalled()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'Editors only' })), 'Editors only'],
    ['a network failure', () => Promise.reject(new Error('Failed to fetch')), 'Failed to fetch'],
  ])('shows the reason after %s, keeps the list, and can be tried again', async (_, outcome, text) => {
    remove.mockImplementationOnce(outcome).mockResolvedValueOnce(removed([101, 102, 103]))
    const { lookup } = await show(select(), undefined, select({ writeups: [], total: 0, total_pages: 0 }))
    giveReason('spam')
    fireEvent.click(axe())
    confirm()
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(lookup).toHaveBeenCalledTimes(1)
    expect(boxFor('Coffee')).toBeInTheDocument()
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())

    fireEvent.click(axe())
    confirm()
    expect(await screen.findByText(/has no writeups/)).toBeInTheDocument()
    expect(remove).toHaveBeenCalledTimes(2)
  })
})
