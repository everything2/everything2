import React from 'react'
import { render, screen, fireEvent, waitFor, act } from '@testing-library/react'
import Document from './Document'
import fixture from '../../__fixtures__/pagestate/document.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Document (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Document data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Document data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// PUT /api/documents/:id (Everything::API::documents::update).
describe('Document editing', () => {
  // Reading in the editor the first time is slow on a busy machine; don't let findBy wait for it
  beforeAll(() => import('../DocumentEditor'), 30000)

  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const doctext = '<p>See [Coffee] and &#91;brackets&#93;</p>'
  const saved = (text) => reply({ success: 1, document: { node_id: 900, title: 'House rules', doctext: text } })
  const editor = { node_id: 5, title: 'alice', guest: 0, editor: 1, admin: 0 }
  const makeData = (o = {}) => ({
    type: 'document',
    displaytype: 'display',
    document: { node_id: 900, title: 'House rules', doctext, author: { node_id: 113, title: 'root' } },
    can_edit: 1,
    ...o,
  })
  // The editor is downloaded when it's needed
  const editorReady = () => screen.findByText('Editing: House rules')
  const press = (name) => fireEvent.click(screen.getByRole('button', { name }))
  const htmlBox = () => screen.getByRole('textbox')
  const typeHtml = (value) => fireEvent.change(htmlBox(), { target: { value } })

  beforeEach(() => {
    localStorage.removeItem('e2_editor_mode')
    global.fetch = jest.fn()
  })
  afterEach(() => {
    localStorage.removeItem('e2_editor_mode')
    delete global.fetch
  })

  it('saves HTML as typed and shows the new text', async () => {
    localStorage.setItem('e2_editor_mode', 'html')
    global.fetch.mockResolvedValue(saved('No <b>running</b> near [Tea]'))
    render(<Document data={makeData()} user={editor} />)
    press('Edit this document')
    await editorReady()
    expect(htmlBox()).toHaveValue(doctext)
    typeHtml('No <b>running</b> near [Tea]')
    press('Save')

    expect(await screen.findByRole('button', { name: 'Edit this document' })).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/documents/900')
    expect(opts.method).toBe('PUT')
    expect(JSON.parse(opts.body)).toEqual({ doctext: 'No <b>running</b> near [Tea]' })
    expect(screen.getByText('running')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Tea' })).toHaveAttribute('href', '/title/Tea')
    expect(screen.queryByRole('link', { name: 'Coffee' })).toBeNull()
  })

  it('saves from the rich editor without harming links or literal brackets', async () => {
    global.fetch.mockResolvedValue(saved(doctext))
    render(<Document data={makeData()} user={editor} />)
    press('Edit this document')
    await editorReady()
    press('Save')
    await screen.findByRole('button', { name: 'Edit this document' })
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ doctext })
  })

  it('opens straight in the editor for displaytype=edit', async () => {
    render(<Document data={makeData({ displaytype: 'edit' })} user={editor} />)
    expect(await editorReady()).toBeInTheDocument()
  })

  it('remembers a switch to HTML editing and carries the text over', async () => {
    global.fetch.mockResolvedValue(reply({ tiptap_editor_raw: 1 }))
    render(<Document data={makeData({ displaytype: 'edit' })} user={editor} />)
    await editorReady()
    fireEvent.click(screen.getByTitle('Switch to raw HTML editing'))
    expect(htmlBox()).toHaveValue(doctext)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/preferences/set')
    expect(global.fetch.mock.calls[0][1].method).toBe('POST')
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ tiptap_editor_raw: 1 })
    expect(localStorage.getItem('e2_editor_mode')).toBe('html')
  })

  it('throws the edits away on Cancel, with no request', async () => {
    localStorage.setItem('e2_editor_mode', 'html')
    render(<Document data={makeData()} user={editor} />)
    press('Edit this document')
    await editorReady()
    typeHtml('Never mind')
    press('Cancel')
    expect(screen.getByRole('link', { name: 'Coffee' })).toBeInTheDocument()
    expect(screen.queryByText('Never mind')).toBeNull()
    press('Edit this document')
    await editorReady()
    expect(htmlBox()).toHaveValue(doctext)
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('locks the buttons while it saves', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<Document data={makeData({ displaytype: 'edit' })} user={editor} />)
    await editorReady()
    press('Save')
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    expect(screen.getByRole('button', { name: 'Cancel' })).toBeDisabled()
    finish(saved(doctext))
    expect(await screen.findByRole('button', { name: 'Edit this document' })).toBeInTheDocument()
  })

  it.each([
    ["the server's reason after a refusal", () => Promise.resolve(reply({ success: 0, error: 'Permission denied' })), 'Error: Permission denied'],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Error: offline'],
  ])('shows %s, keeps the edits, and can be tried again', async (_, outcome, text) => {
    localStorage.setItem('e2_editor_mode', 'html')
    global.fetch.mockImplementationOnce(outcome).mockResolvedValueOnce(saved('Second draft'))
    render(<Document data={makeData({ displaytype: 'edit' })} user={editor} />)
    await editorReady()
    typeHtml('Second draft')
    press('Save')
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(htmlBox()).toHaveValue('Second draft')

    press('Save')
    expect(await screen.findByRole('button', { name: 'Edit this document' })).toBeInTheDocument()
    expect(screen.getByText('Second draft')).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('offers a member who cannot edit only the weblog button, and a guest nothing', () => {
    const { unmount } = render(<Document data={makeData({ can_edit: 0 })} user={{ ...editor, editor: 0 }} />)
    expect(screen.getAllByRole('button').map((b) => b.title)).toEqual(['Add to weblog'])
    unmount()
    render(<Document data={makeData({ can_edit: 0 })} user={{ ...editor, guest: 1, editor: 0 }} />)
    expect(screen.queryByRole('button')).toBeNull()
  })

  // GET /api/weblog/available, then POST /api/weblog/:usergroup (Everything::API::weblog).
  describe('adding it to a weblog', () => {
    const groups = reply({
      success: 1,
      groups: [
        { node_id: 114, title: 'gods', ify_display: 'Godify!' },
        { node_id: 838015, title: 'edev' },
      ],
    })
    const added = reply({ success: 1, message: 'Entry added to weblog', weblog_id: 838015, to_node: 900 })
    const pick = (value) => fireEvent.change(screen.getByRole('combobox'), { target: { value } })
    const open = async () => {
      render(<Document data={makeData()} user={editor} />)
      press('Add to weblog')
      await screen.findByRole('combobox')
    }

    afterEach(() => jest.useRealTimers())

    it('posts to the chosen usergroup, says so, then closes', async () => {
      jest.useFakeTimers()
      global.fetch.mockResolvedValueOnce(groups).mockResolvedValueOnce(added)
      await open()
      expect(global.fetch.mock.calls[0][0]).toBe('/api/weblog/available')
      expect(screen.getByRole('option', { name: 'Godify! (gods)' })).toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'Post to usergroup' })).toBeDisabled()

      pick('838015')
      press('Post to usergroup')
      expect(await screen.findByText('Posted to edev')).toBeInTheDocument()
      const [url, opts] = global.fetch.mock.calls[1]
      expect(url).toBe('/api/weblog/838015')
      expect(opts.method).toBe('POST')
      expect(JSON.parse(opts.body)).toEqual({ to_node: 900 })
      act(() => { jest.advanceTimersByTime(1500) })
      expect(screen.queryByText('Add to Weblog')).toBeNull()
    })

    it.each([
      [
        "the server's reason after a refusal",
        () => Promise.resolve(reply({ success: 0, error: 'You do not have permission to post to this usergroup' })),
        'You do not have permission to post to this usergroup',
      ],
      ['a message after a network failure', () => Promise.reject(new Error('offline')), 'offline'],
    ])('shows %s, keeps the choice, and can be tried again', async (_, outcome, text) => {
      global.fetch.mockResolvedValueOnce(groups).mockImplementationOnce(outcome).mockResolvedValueOnce(added)
      await open()
      pick('838015')
      press('Post to usergroup')
      expect(await screen.findByText(text)).toBeInTheDocument()
      expect(screen.getByRole('combobox')).toHaveValue('838015')

      await waitFor(() => expect(screen.getByRole('button', { name: 'Post to usergroup' })).toBeEnabled())
      press('Post to usergroup')
      expect(await screen.findByText('Posted to edev')).toBeInTheDocument()
      expect(screen.queryByText(text)).toBeNull()
    })

    it('tells a member with no usergroups so', async () => {
      global.fetch.mockResolvedValue(reply({ success: 1, groups: [] }))
      render(<Document data={makeData()} user={editor} />)
      press('Add to weblog')
      expect(await screen.findByText(/don't have permission to post to any usergroup weblogs/)).toBeInTheDocument()
      expect(screen.queryByRole('combobox')).toBeNull()
    })
  })
})
