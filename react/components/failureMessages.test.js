import React from 'react'
import { render, screen, fireEvent, act, waitFor } from '@testing-library/react'
import Notifications from './Nodelets/Notifications'
import RecentNodes from './Nodelets/RecentNodes'
import MobileNotificationsModal from './Layout/MobileNotificationsModal'
import AddToCategoryModal from './AddToCategoryModal'
import E2CollaborationNodes from './Documents/E2CollaborationNodes'
import Schema from './Documents/Schema'
import Draft from './Documents/Draft'
import { DraftEditor } from './Documents/EditorBeta'
import UsergroupEditor from './UsergroupEditor'

jest.mock('./NodeletContainer', () => ({ children }) => <div>{children}</div>)
jest.mock('./ParseLinks', () => ({ text }) => <span>{text}</span>)

// A button whose request fails says so, next to it (#5231). Each is tried with the server saying
// no, and with no answer at all.
const cooled = { notified_id: 7, text: 'Someone cooled your writeup' }
const draft = { node_id: 123, title: 'Mine', status: 'private', doctext: 'a', createtime: '2025-01-15' }
const editor = { drafts: [draft], username: 'me', statuses: ['private'], pagination: { limit: 1, offset: 0, total: 2, has_more: 1 } }

const press = (name) => () => fireEvent.click(screen.getByRole('button', { name }))
const cases = {
  'dismissing a notification': {
    page: <Notifications nodeletIsOpen notificationsData={{ notifications: [cooled] }} />,
    act: press('Dismiss notification'), stays: cooled.text
  },
  'dismissing one on a phone': {
    page: <MobileNotificationsModal isOpen onClose={() => {}} />,
    before: { notifications: [cooled] },
    act: press('Dismiss notification'), stays: cooled.text
  },
  'clearing Recent Nodes': {
    page: <RecentNodes recentNodes={[{ node_id: 1, title: 'tea' }]} />,
    act: () => fireEvent.click(document.querySelector('.recent-nodes__clear-btn')), stays: 'tea'
  },
  'loading the categories': { page: <AddToCategoryModal isOpen nodeId={1} user={{ level: 2 }} onClose={() => {}} />, act: () => {} },
  'creating a collaboration': {
    page: <E2CollaborationNodes />,
    act: () => {
      fireEvent.change(screen.getByPlaceholderText('New node title'), { target: { value: 'plans' } })
      press('create')()
    }
  },
  'searching drafts': {
    page: <DraftEditor data={editor} />, stays: 'Mine',
    act: () => fireEvent.change(screen.getByPlaceholderText('Search drafts...'), { target: { value: 'tea' } })
  },
  'loading more drafts': { page: <DraftEditor data={editor} />, act: press('Load More Drafts'), stays: 'Mine' },
  "opening a draft's history": {
    page: <DraftEditor data={{ ...editor, prefer_raw_html: 1 }} />,
    first: () => fireEvent.click(screen.getByText('Mine')), act: press('Version History')
  }
}

describe('says so when it fails', () => {
  beforeEach(() => { jest.spyOn(console, 'error').mockImplementation(() => {}) })
  afterEach(() => { jest.restoreAllMocks(); delete global.fetch })

  const ok = (body) => ({ ok: true, status: 200, json: async () => body })
  const start = async ({ page, before = { success: 1 } }) => {
    global.fetch = jest.fn(async () => ok(before))
    await act(async () => { render(page) })
  }

  describe.each(Object.entries(cases))('%s', (name, it_) => {
    it.each([
      ['refused', async () => ok({ success: 0, error: 'Not today' }), 'Not today'],
      ['no answer', async () => { throw new Error('offline') }, /could not|was not|were not|did not/]
    ])('%s', async (_, answer, message) => {
      // The categories are asked for as the dialog opens
      if (name === 'loading the categories') {
        global.fetch = jest.fn(answer)
        render(it_.page)
      } else {
        await start(it_)
        it_.first?.()
        global.fetch.mockImplementation(answer)
        await act(async () => { it_.act() })
      }
      expect(await screen.findByText(message)).toBeInTheDocument()
      if (it_.stays) expect(screen.getByText(it_.stays)).toBeInTheDocument()
      expect(screen.queryByText(/No categories available|No previous versions|No drafts found/)).toBeNull()
    })
  })

  it('copying', async () => {
    const clipboard = navigator.clipboard
    Object.assign(navigator, { clipboard: { writeText: async () => { throw new Error('not allowed') } } })
    render(<Schema data={{ schema: { node_id: 1, title: 's', doctext: '<a/>' } }} user={{}} />)
    await act(async () => { press(/Copy/)() })
    expect(screen.getByRole('alert')).toHaveTextContent('It could not be copied')
    Object.assign(navigator, { clipboard })
  })

  it('autosave, until one works', async () => {
    jest.useFakeTimers()
    try {
      await start({ page: <DraftEditor data={{ ...editor, prefer_raw_html: 1 }} /> })
      fireEvent.click(screen.getByText('Mine'))
      fireEvent.change(document.querySelector('textarea'), { target: { value: 'ab' } })
      global.fetch.mockRejectedValue(new Error('offline'))
      await act(async () => { await jest.advanceTimersByTimeAsync(60000) })
      expect(screen.getByRole('alert')).toHaveTextContent('The draft was not autosaved')

      global.fetch.mockImplementation(async () => ok({ success: 1, saved: 1 }))
      await act(async () => { await jest.advanceTimersByTimeAsync(60000) })
      expect(screen.queryByRole('alert')).toBeNull()
      expect(screen.getByText(/Autosaved at/)).toBeInTheDocument()
    } finally {
      jest.useRealTimers()
    }
  })
})

it("takes the review badge off a draft that's been reviewed", async () => {
  global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ success: 1, status: 'private' }) }))
  const { container } = render(<Draft user={{ node_id: 1, editor: true }} data={{ draft: {
    node_id: 5, title: 'd', doctext: 'x', publication_status: 'review', author: { node_id: 2, title: 'al' }, is_author: 0, can_edit: 1
  } }} />)
  const before = container.textContent
  fireEvent.click(screen.getByRole('button', { name: /mark reviewed/i }))
  expect(before).toMatch(/in review/)
  await waitFor(() => expect(container.textContent).not.toMatch(/review/i))
})

it('adds a group member once for a double click', async () => {
  global.fetch = jest.fn(async (url) => ({ ok: true, json: async () => (url.includes('node_search')
    ? { success: 1, results: [{ node_id: 100, title: 'newuser', type: 'user' }] }
    : { group: [] }) }))
  render(<UsergroupEditor isOpen onClose={() => {}} usergroup={{ node_id: 3, title: 'g', group: [] }} />)
  fireEvent.change(screen.getByPlaceholderText(/Search for users/), { target: { value: 'newuser' } })
  const found = await screen.findByText('newuser')
  await act(async () => { fireEvent.click(found); fireEvent.click(found) })
  expect(global.fetch.mock.calls.filter(([url]) => url.endsWith('/adduser'))).toHaveLength(1)
  expect(screen.getByText('Members (1)')).toBeInTheDocument()
})
