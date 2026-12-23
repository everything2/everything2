import React from 'react'
import { render, screen, fireEvent, waitFor, act } from '@testing-library/react'
import DebatecommentEdit from './DebatecommentEdit'
import editFixture from '../../__fixtures__/pagestate/debatecommentEdit.json'
import replytoFixture from '../../__fixtures__/pagestate/debatecommentReplyto.json'

// Fixture-backed coverage (PageState 2a, #4255): DebatecommentEdit serves BOTH the
// `debatecommentEdit` (edit) and `debatecommentReplyto` (reply) views, so it's exercised
// against both real normalized /api/pagestate payloads (captured from a seeded debate
// node, tools/seeds.pl, as an authenticated request).
describe.each([
  ['debatecommentEdit', editFixture],
  ['debatecommentReplyto', replytoFixture],
])('DebatecommentEdit (%s real pagestate fixture)', (label, fixture) => {
  it('mounts against the captured payload', () => {
    const { container } = render(
      <DebatecommentEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />
    )
    expect(container).toBeTruthy()
  })

  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })

  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<DebatecommentEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('DebatecommentEdit reply view', () => {
  const replyFixture = require('../../__fixtures__/pagestate/debatecommentReplyto.json')

  it('renders the parent comment through the content sanitizer', () => {
    const data = {
      ...replyFixture.contentData,
      mode: 'replyto',
      parent: { ...(replyFixture.contentData.parent || {}), doctext: '<p>See [Coffee] <form><input name="q"></form><span data-x="1">here</span></p>' },
    }
    const { container } = render(<DebatecommentEdit data={data} e2={replyFixture} user={replyFixture.user || {}} />)
    const parent = container.querySelector('.dc-edit__parent-content')
    expect(parent.querySelector('a[href="/title/Coffee"]')).not.toBeNull()
    expect(parent.querySelector('form, input, [data-x]')).toBeNull()
    expect(parent.textContent).toContain('here')
  })
})

// POST /api/debatecomments/:id/action/{save,reply} (Everything::API::debatecomments).
describe('DebatecommentEdit saving', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const doctext = '<p>See [Coffee] and &#91;brackets&#93;</p>'
  const comment = { node_id: 70, title: 'On tea', doctext, author: { node_id: 5, title: 'alice' } }
  const shared = {
    debatecomment: comment,
    root: { node_id: 60, title: 'Drinks' },
    usergroup: { node_id: 114, title: 'gods' },
  }
  const editData = { ...shared, type: 'debatecommentEdit', mode: 'edit' }
  const replyData = { ...shared, type: 'debatecommentReplyto', mode: 'replyto', parent: comment }
  const titleBox = () => screen.getByPlaceholderText('Enter title...')
  const htmlBox = () => screen.getByLabelText('Content (HTML)')
  const type = (box, value) => fireEvent.change(box, { target: { value } })
  const press = (name) => fireEvent.click(screen.getByRole('button', { name }))
  const originalLocation = window.location

  beforeEach(() => {
    localStorage.removeItem('e2_editor_mode')
    global.fetch = jest.fn()
    delete window.location
    window.location = { href: 'http://localhost/start' }
  })
  afterEach(() => {
    jest.useRealTimers()
    localStorage.removeItem('e2_editor_mode')
    window.location = originalLocation
    delete global.fetch
  })

  it('saves an edit, with the text unharmed by the rich editor, then returns to the comment', async () => {
    jest.useFakeTimers()
    global.fetch.mockResolvedValue(reply({ success: 1, message: 'Comment saved' }))
    render(<DebatecommentEdit data={editData} />)
    expect(titleBox()).toHaveValue('On tea')
    type(titleBox(), '  On green tea ')
    press('Save Changes')

    expect(await screen.findByText('Comment saved!')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/debatecomments/70/action/save')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ title: 'On green tea', doctext })
    act(() => { jest.advanceTimersByTime(1000) })
    expect(window.location.href).toBe('/?node_id=70')
  })

  it('posts a reply typed as HTML, then goes to the top of the discussion', async () => {
    jest.useFakeTimers()
    localStorage.setItem('e2_editor_mode', 'html')
    global.fetch.mockResolvedValue(reply({ success: 1, node_id: 71, message: 'Reply created' }))
    render(<DebatecommentEdit data={replyData} />)
    expect(titleBox()).toHaveValue('re: On tea')
    expect(htmlBox()).toHaveValue('')
    type(htmlBox(), 'I prefer <b>coffee</b>')
    press('Post Reply')

    expect(await screen.findByText('Reply created!')).toBeInTheDocument()
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/debatecomments/70/action/reply')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ title: 're: On tea', doctext: 'I prefer <b>coffee</b>' })
    act(() => { jest.advanceTimersByTime(1000) })
    expect(window.location.href).toBe('/?node_id=60')
  })

  it('does not stack up "re:" when replying to a reply', () => {
    const again = { ...comment, title: 're: On tea' }
    render(<DebatecommentEdit data={{ ...replyData, debatecomment: again, parent: again }} />)
    expect(titleBox()).toHaveValue('re: On tea')
  })

  it('remembers a switch to HTML editing and carries the text over', async () => {
    global.fetch.mockResolvedValue(reply({ tiptap_editor_raw: 1 }))
    render(<DebatecommentEdit data={editData} />)
    fireEvent.click(screen.getByTitle('Switch to raw HTML editing'))
    expect(htmlBox()).toHaveValue(doctext)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/preferences/set')
    expect(global.fetch.mock.calls[0][1].method).toBe('POST')
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ tiptap_editor_raw: 1 })
    expect(localStorage.getItem('e2_editor_mode')).toBe('html')
  })

  it('sends nothing without a title', () => {
    render(<DebatecommentEdit data={editData} />)
    type(titleBox(), '   ')
    press('Save Changes')
    expect(screen.getByText('Title is required')).toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('locks the form while it saves', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<DebatecommentEdit data={editData} />)
    press('Save Changes')
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    expect(screen.getByRole('button', { name: 'Cancel' })).toBeDisabled()
    expect(titleBox()).toBeDisabled()
    finish(reply({ success: 0, error: 'Permission denied' }))
    expect(await screen.findByText('Permission denied')).toBeInTheDocument()
  })

  it.each([
    [
      "the server's reason after a refusal",
      () => Promise.resolve(reply({ success: 0, error: 'Only the author or admins can edit this comment' })),
      'Only the author or admins can edit this comment',
    ],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Network error: offline'],
  ])('shows %s, stays put with the edits, and can be tried again', async (_, outcome, text) => {
    jest.useFakeTimers()
    global.fetch.mockImplementationOnce(outcome).mockResolvedValueOnce(reply({ success: 1, message: 'Comment saved' }))
    render(<DebatecommentEdit data={editData} />)
    type(titleBox(), 'On green tea')
    press('Save Changes')
    expect(await screen.findByText(text)).toBeInTheDocument()
    act(() => { jest.advanceTimersByTime(5000) })
    expect(window.location.href).toBe('http://localhost/start')
    expect(titleBox()).toHaveValue('On green tea')

    press('Save Changes')
    expect(await screen.findByText('Comment saved!')).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('stays locked once posted, so a second click cannot post it twice', async () => {
    global.fetch.mockResolvedValue(reply({ success: 1, node_id: 71 }))
    render(<DebatecommentEdit data={replyData} />)
    const post = screen.getAllByRole('button').find((b) => /post|reply/i.test(b.textContent))
    fireEvent.click(post)
    expect(await screen.findByText('Reply created!')).toBeInTheDocument()
    expect(post).toBeDisabled()
    fireEvent.click(post)
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it.each([
    ['edit', 'You do not have permission to edit this discussion.'],
    ['replyto', 'You do not have permission to reply to this discussion.'],
  ])('explains a refusal to %s, which arrives without the comment', (mode, text) => {
    render(<DebatecommentEdit data={{ mode, permission_denied: 1 }} />)
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('cancels back to the comment without saving', () => {
    render(<DebatecommentEdit data={editData} />)
    type(titleBox(), 'Never mind')
    press('Cancel')
    expect(window.location.href).toBe('/?node_id=70')
    expect(global.fetch).not.toHaveBeenCalled()
  })
})
