import React from 'react'
import { render, screen, fireEvent, waitFor, within, act } from '@testing-library/react'
import { openAt } from '../../test-utils'
import EditorBeta, { DraftEditor } from './EditorBeta'

const mockEditor = {
  commands: { setContent: jest.fn() },
  getHTML: jest.fn(() => '<p>Test content</p>'),
}

// Mock Tiptap editor - the real editor requires a DOM environment
jest.mock('@tiptap/react', () => ({
  // The same editor on every render, as in the real one
  useEditor: jest.fn(() => mockEditor),
  EditorContent: () => (
    <div className="e2-editor-content" data-testid="editor-content">
      Mock Editor Content
    </div>
  ),
}))

// Mock the MenuBar component
jest.mock('../Editor/MenuBar', () => {
  return function MockMenuBar() {
    return <div data-testid="menu-bar">Mock Menu Bar</div>
  }
})

// Mock the E2LinkExtension
jest.mock('../Editor/E2LinkExtension', () => ({
  E2Link: {},
  convertToE2Syntax: jest.fn((html) => html),
}))

// Mock the RawBracketExtension
jest.mock('../Editor/RawBracketExtension', () => ({
  RawBracket: {},
  convertRawBracketsToEntities: jest.fn((html) => html),
  convertEntitiesToRawBrackets: jest.fn((html) => html),
}))

// Mock shared editor utilities
jest.mock('../Editor/useE2Editor', () => ({
  getE2EditorExtensions: jest.fn(() => []),
}))

// Mock fetch for API calls
global.fetch = jest.fn(() =>
  Promise.resolve({
    ok: true,
    json: () => Promise.resolve({ success: true }),
  })
)

describe('EditorBeta', () => {
  const mockData = {
    drafts: [],
  }

  beforeEach(() => {
    jest.clearAllMocks()
    // Reset fetch mock with default successful response
    global.fetch.mockReset()
    global.fetch.mockImplementation(() =>
      Promise.resolve({
        ok: true,
        json: () => Promise.resolve({ success: true }),
      })
    )
  })

  describe('the viewer', () => {
    it('sees their drafts', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByText('Your Drafts')).toBeInTheDocument()
    })

    it('renders the viewer identity from the user prop, not contentData', () => {
      const { container } = render(
        <DraftEditor data={mockData} user={{ title: 'alice' }} />
      )

      // The logged-in viewer's name is sourced from e2.user.title (the `user`
      // prop), not a duplicated `username` key in contentData.
      expect(container.textContent).toContain('alice')
    })
  })

  describe('UI elements', () => {
    it('renders title input', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByPlaceholderText('Enter draft title...')).toBeInTheDocument()
    })

    it('renders the editor menu bar', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByTestId('menu-bar')).toBeInTheDocument()
    })

    it('renders the editor content area', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByTestId('editor-content')).toBeInTheDocument()
    })

    it('renders status dropdown with all statuses', () => {
      render(<DraftEditor data={mockData} />)

      const select = screen.getByRole('combobox')
      expect(select).toBeInTheDocument()

      // Check all status options are present
      expect(screen.getByRole('option', { name: 'private' })).toBeInTheDocument()
      expect(screen.getByRole('option', { name: 'shared' })).toBeInTheDocument()
      expect(screen.getByRole('option', { name: 'findable' })).toBeInTheDocument()
      expect(screen.getByRole('option', { name: 'review' })).toBeInTheDocument()
    })

    it('renders Hide Preview button (preview shown by default)', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByRole('button', { name: 'Hide Preview' })).toBeInTheDocument()
    })

    it('renders Create Draft button when no draft selected', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByRole('button', { name: 'Create Draft' })).toBeInTheDocument()
    })

  })

  describe('drafts sidebar', () => {
    it('shows empty state when no drafts', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByText('No drafts yet. Your drafts will appear here.')).toBeInTheDocument()
    })

    it('shows drafts when provided', () => {
      const dataWithDrafts = {
        ...mockData,
        drafts: [
          {
            node_id: 123,
            title: 'My First Draft',
            status: 'private',
            doctext: '<p>Draft content</p>',
            createtime: '2025-01-15',
          },
          {
            node_id: 456,
            title: 'Second Draft',
            status: 'review',
            doctext: '<p>More content</p>',
            createtime: '2025-01-14',
          },
        ],
      }

      render(<DraftEditor data={dataWithDrafts} />)

      expect(screen.getByText('My First Draft')).toBeInTheDocument()
      expect(screen.getByText('Second Draft')).toBeInTheDocument()
    })

    it('dates drafts the way other lists do (#4875)', () => {
      render(<DraftEditor data={{ ...mockData, drafts: [{ node_id: 123, title: 'Dated Draft', status: 'private', doctext: '', createtime: '2025-12-05 13:23:00' }] }} />)
      expect(screen.getByText('Dec 5, 2025')).toBeInTheDocument()
      expect(screen.queryByText('2025-12-05')).toBeNull()
    })

    it('renders + New Draft button', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.getByRole('button', { name: '+ New Draft' })).toBeInTheDocument()
    })

    it('can collapse sidebar', () => {
      render(<DraftEditor data={mockData} />)

      const collapseButton = screen.getByRole('button', { name: '<' })
      expect(collapseButton).toBeInTheDocument()

      fireEvent.click(collapseButton)

      // After collapse, button text should change to '>'
      expect(screen.getByRole('button', { name: '>' })).toBeInTheDocument()
    })
  })

  describe('draft selection', () => {
    it('loads draft content when clicking on a draft', () => {
      const dataWithDrafts = {
        ...mockData,
        drafts: [
          {
            node_id: 123,
            title: 'My First Draft',
            status: 'private',
            doctext: '<p>Draft content</p>',
            createtime: '2025-01-15',
          },
        ],
      }

      render(<DraftEditor data={dataWithDrafts} />)

      const draftItem = screen.getByText('My First Draft')
      fireEvent.click(draftItem)

      // Title input should be populated
      expect(screen.getByDisplayValue('My First Draft')).toBeInTheDocument()

      // Button should change to "Save" when draft is selected
      expect(screen.getByRole('button', { name: 'Save' })).toBeInTheDocument()
    })

    it('opens a draft from the keyboard', () => {
      const drafts = [{ node_id: 123, title: 'My First Draft', status: 'private', doctext: '<p>Draft content</p>', createtime: '2025-01-15' }]
      render(<DraftEditor data={{ ...mockData, drafts }} />)

      const draft = screen.getByRole('button', { name: /My First Draft/ })
      expect(draft.tabIndex).toBe(0)
      fireEvent.keyDown(draft, { key: 'Enter' })
      expect(screen.getByDisplayValue('My First Draft')).toBeInTheDocument()
    })

    it('shows Version History button when draft is selected', () => {
      const dataWithDrafts = {
        ...mockData,
        drafts: [
          {
            node_id: 123,
            title: 'My Draft',
            status: 'private',
            doctext: '<p>Content</p>',
            createtime: '2025-01-15',
          },
        ],
      }

      render(<DraftEditor data={dataWithDrafts} />)

      // Click on draft to select it
      fireEvent.click(screen.getByText('My Draft'))

      // Version History button should appear
      expect(screen.getByRole('button', { name: 'Version History' })).toBeInTheDocument()
    })

    describe('restoring a version', () => {
      const version = { autosave_id: 7, createtime: '2025-01-14 10:00:00', save_type: 'manual', content_length: 20, doctext: '<p>Earlier</p>' }
      const restore = async (answer) => {
        global.fetch = jest.fn(async (url) => ({ ok: true, json: async () => (
          url.endsWith('/restore') ? answer() : url.endsWith('/history') ? { success: 1, versions: [version] } : { success: 1, autosaves: [version] }) }))
        render(<DraftEditor data={{ ...mockData, drafts: [{ node_id: 123, title: 'My Draft', status: 'private', doctext: '<p>Later</p>', createtime: '2025-01-15' }] }} />)
        fireEvent.click(screen.getByText('My Draft'))
        fireEvent.click(screen.getByRole('button', { name: 'Version History' }))
        fireEvent.click(await screen.findByText('Saved', { selector: '.editor-beta-version-badge' }))
        fireEvent.click(screen.getByRole('button', { name: 'Restore This Version' }))
      }

      it('puts the text that comes back in the editor, without asking again', async () => {
        await restore(() => ({ success: 1, doctext: '<p>Earlier</p>' }))
        await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Version History' })).not.toBeInTheDocument())
        expect(global.fetch.mock.calls.filter(([url]) => url.startsWith('/api/drafts/123'))).toEqual([])
      })

      it("says so when it couldn't be", async () => {
        await restore(() => ({ success: 0, error: 'not_found', message: 'Version not found' }))
        expect(await screen.findByRole('alert')).toHaveTextContent('Version not found')
        expect(screen.getByRole('button', { name: 'Restore This Version' })).toBeEnabled()
      })
    })

    it('hides Version History button when no draft selected', () => {
      render(<DraftEditor data={mockData} />)

      expect(screen.queryByRole('button', { name: 'Version History' })).not.toBeInTheDocument()
    })
  })

  describe('creating drafts', () => {
    it('calls API when Create Draft is clicked', async () => {
      global.fetch.mockResolvedValueOnce({
        json: () =>
          Promise.resolve({
            success: true,
            draft: {
              node_id: 999,
              title: 'New Draft',
              status: 'private',
            },
          }),
      })

      render(<DraftEditor data={mockData} />)

      // Enter a title
      const titleInput = screen.getByPlaceholderText('Enter draft title...')
      fireEvent.change(titleInput, { target: { value: 'New Draft' } })

      // Click Create Draft
      const createButton = screen.getByRole('button', { name: 'Create Draft' })
      fireEvent.click(createButton)

      await waitFor(() => {
        expect(global.fetch).toHaveBeenCalledWith('/api/drafts', expect.objectContaining({
          method: 'POST',
          body: expect.stringContaining('New Draft'),
        }))
      })
    })
  })

  describe('saving drafts', () => {
    it('calls update API when Save is clicked on existing draft', async () => {
      const dataWithDrafts = {
        ...mockData,
        drafts: [
          {
            node_id: 123,
            title: 'Existing Draft',
            status: 'private',
            doctext: '<p>Original content</p>',
            createtime: '2025-01-15',
          },
        ],
      }

      global.fetch.mockResolvedValueOnce({
        json: () =>
          Promise.resolve({
            success: true,
            updated: { doctext: 1 },
            draft_id: 123,
          }),
      })

      render(<DraftEditor data={dataWithDrafts} />)

      // Select the draft
      fireEvent.click(screen.getByText('Existing Draft'))

      // Click Save
      const saveButton = screen.getByRole('button', { name: 'Save' })
      fireEvent.click(saveButton)

      await waitFor(() => {
        expect(global.fetch).toHaveBeenCalledWith('/api/drafts/123', expect.objectContaining({
          method: 'PUT',
          body: expect.any(String),
        }))
      })
    })
  })

  describe('publishing', () => {
    const drafts = [{ node_id: 123, title: 'Untitled Draft', status: 'private', doctext: '<p>Text</p>', createtime: '2025-01-15', collaborators: '' }]
    const open = () => {
      render(<DraftEditor data={{ ...mockData, drafts }} />)
      fireEvent.click(screen.getByText('Untitled Draft'))
      fireEvent.change(screen.getByPlaceholderText('Enter draft title...'), { target: { value: 'My Essay' } })
      fireEvent.click(screen.getByRole('button', { name: 'Publish...' }))
    }

    it('saves what is on the screen first, and starts from the new title', async () => {
      global.fetch.mockImplementation(async (url) => ({
        ok: true, json: async () => (url === '/api/drafts/123' ? { success: 1, updated: { title: 'My Essay' } } : { success: 1, writeuptypes: [] })
      }))
      open()
      expect(await screen.findByPlaceholderText(/enter the e2node title/i)).toHaveValue('My Essay')
      const [url, options] = global.fetch.mock.calls[0]
      expect([url, options.method, JSON.parse(options.body).title]).toEqual(['/api/drafts/123', 'PUT', 'My Essay'])
    })

    it('goes no further when that is refused', async () => {
      global.fetch.mockImplementation(async () => ({ ok: true, json: async () => ({ success: 0, message: 'Not today' }) }))
      open()
      expect(await screen.findByText('Not today')).toBeInTheDocument()
      expect(screen.queryByPlaceholderText(/enter the e2node title/i)).toBeNull()
    })
  })

  it('autosaves in HTML mode while the author keeps typing', async () => {
    jest.useFakeTimers()
    try {
      global.fetch.mockImplementation(async () => ({ ok: true, json: async () => ({ success: 1, saved: 1 }) }))
      render(<DraftEditor data={{ ...mockData, drafts: [{ node_id: 123, title: 'Mine', status: 'private', doctext: 'a', createtime: '2025-01-15' }], prefer_raw_html: 1 }} />)
      fireEvent.click(screen.getByText('Mine'))
      const text = document.querySelector('textarea')
      for (let i = 1; i <= 7; i++) {
        fireEvent.change(text, { target: { value: 'a'.repeat(i + 1) } })
        await act(async () => { jest.advanceTimersByTime(10000) })
      }
      const saves = global.fetch.mock.calls.filter(([url]) => url === '/api/autosave')
      expect(saves.map(([, options]) => JSON.parse(options.body))).toEqual([{ node_id: 123, doctext: 'a'.repeat(7) }])
    } finally {
      jest.useRealTimers()
    }
  })

  describe('collaborators (#4773)', () => {
    it('can be set on a draft made a moment ago', async () => {
      global.fetch.mockImplementation(async (url) => ({
        ok: true, json: async () => (url === '/api/drafts' ? { success: 1, draft: { node_id: 9, title: 'New', status: 'private' } } : { success: 1, updated: { collaborators: 'alice' } })
      }))
      render(<DraftEditor data={mockData} />)
      fireEvent.click(screen.getByRole('button', { name: 'Create Draft' }))
      fireEvent.change(await screen.findByLabelText('Collaborators'), { target: { value: 'alice' } })
      fireEvent.click(screen.getByRole('button', { name: 'Save' }))
      await waitFor(() => expect(global.fetch).toHaveBeenCalledTimes(2))
      expect(JSON.parse(global.fetch.mock.calls[1][1].body).collaborators).toBe('alice')
      await waitFor(() => expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled())
    })

    const draftWith = (extra = {}) => ({
      ...mockData,
      drafts: [
        {
          node_id: 123,
          title: 'Shared Draft',
          status: 'shared',
          doctext: '<p>Text</p>',
          createtime: '2025-01-15',
          collaborators: 'normaluser8',
          ...extra,
        },
      ],
    })

    it('has no Collaborators field before the draft is saved', () => {
      render(<DraftEditor data={mockData} />)
      expect(screen.queryByLabelText('Collaborators')).not.toBeInTheDocument()
    })

    it('shows the saved list when a draft is opened', () => {
      render(<DraftEditor data={draftWith()} />)
      fireEvent.click(screen.getByText('Shared Draft'))
      expect(screen.getByLabelText('Collaborators')).toHaveValue('normaluser8')
      expect(screen.getByText(/can edit this draft unless you set its status/)).toBeInTheDocument()
    })

    it('sends the list with Save and shows the names as the server stored them', async () => {
      global.fetch.mockResolvedValueOnce({
        json: () =>
          Promise.resolve({
            success: 1,
            updated: { doctext: 1, collaborators: 'normaluser8, edev' },
            draft_id: 123,
          }),
      })
      render(<DraftEditor data={draftWith()} />)
      fireEvent.click(screen.getByText('Shared Draft'))
      fireEvent.change(screen.getByLabelText('Collaborators'), {
        target: { value: 'normaluser8,EDEV' },
      })
      fireEvent.click(screen.getByRole('button', { name: 'Save' }))

      await waitFor(() => {
        expect(screen.getByLabelText('Collaborators')).toHaveValue('normaluser8, edev')
      })
      const body = JSON.parse(global.fetch.mock.calls[0][1].body)
      expect(body.collaborators).toBe('normaluser8,EDEV')
    })

    it('shows why a save was refused instead of only logging it', async () => {
      global.fetch.mockResolvedValueOnce({
        json: () =>
          Promise.resolve({
            success: 0,
            error: 'invalid_collaborators',
            message: 'No user or usergroup called "nobodyatall"',
          }),
      })
      render(<DraftEditor data={draftWith()} />)
      fireEvent.click(screen.getByText('Shared Draft'))
      fireEvent.change(screen.getByLabelText('Collaborators'), {
        target: { value: 'nobodyatall' },
      })
      fireEvent.click(screen.getByRole('button', { name: 'Save' }))

      const alert = await screen.findByRole('alert')
      expect(alert).toHaveTextContent('No user or usergroup called "nobodyatall"')
      // On its own line, so a long name can't push Save out from under the pointer
      expect(alert.closest('.editor-beta-bottom-bar')).toBeNull()
      // What they typed stays, so they can fix it
      expect(screen.getByLabelText('Collaborators')).toHaveValue('nobodyatall')
    })

    it('is not shown on someone else\'s drafts', () => {
      render(<DraftEditor data={{ ...draftWith(), viewingOther: true }} />)
      fireEvent.click(screen.getByText('Shared Draft'))
      expect(screen.queryByLabelText('Collaborators')).not.toBeInTheDocument()
    })
  })

  describe("another member's drafts (?other_user=)", () => {
    const theirs = (n, extra = {}) => ({ node_id: n, title: `Their draft ${n}`, status: 'findable', doctext: '<p>x</p>', createtime: '2025-01-15', ...extra })
    const mine = () => reply({ user: undefined, drafts: [theirs(1, { title: 'My own draft' })] })
    const reply = (extra) => ({ json: () => Promise.resolve({ success: 1, user: { node_id: 9, title: 'normaluser8' }, drafts: [], pagination: { offset: 0, limit: 20, total: 0, has_more: 0 }, ...extra }) })
    beforeEach(() => { openAt('?other_user=normaluser8') })
    afterEach(() => openAt())

    it('shows theirs, read-only, and loads more of theirs', async () => {
      global.fetch
        .mockResolvedValueOnce(reply({ drafts: [theirs(2)], pagination: { offset: 0, limit: 20, total: 21, has_more: 1 } }))
        .mockResolvedValueOnce(reply({ drafts: [theirs(3)], pagination: { offset: 20, limit: 20, total: 21, has_more: 0 } }))
      render(<EditorBeta user={{ title: 'root' }} />)
      expect(screen.queryByText('My own draft')).toBeNull()
      expect(await screen.findByText('Their draft 2')).toBeInTheDocument()
      expect(global.fetch.mock.calls[0][0]).toBe('/api/user_drafts?other_user=normaluser8')
      expect(screen.getByText(/findable drafts \(read-only\)/)).toBeInTheDocument()
      expect(screen.queryByText('My own draft')).toBeNull()
      expect(screen.queryByText('+ New Draft')).toBeNull()

      fireEvent.click(screen.getByRole('button', { name: /load more/i }))
      expect(await screen.findByText('Their draft 3')).toBeInTheDocument()
      expect(global.fetch.mock.calls[1][0]).toBe('/api/user_drafts?other_user=normaluser8&offset=1')
    })

    it("shows your own when the name is yours or nobody's", async () => {
      global.fetch.mockResolvedValueOnce(reply({ user: null })).mockResolvedValueOnce(mine())
      render(<EditorBeta user={{ title: 'root' }} />)
      expect(await screen.findByText('My own draft')).toBeInTheDocument()
      expect(screen.getByText('+ New Draft')).toBeInTheDocument()
      expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/user_drafts?other_user=normaluser8', '/api/drafts'])
    })

    it('shows your own when nobody is named, or why not', async () => {
      openAt()
      global.fetch.mockResolvedValueOnce(mine())
      const { unmount } = render(<EditorBeta user={{ title: 'root' }} />)
      expect(screen.getByText('Loading...')).toBeInTheDocument()
      expect(await screen.findByText('My own draft')).toBeInTheDocument()
      expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/drafts'])
      unmount()

      global.fetch.mockResolvedValueOnce(reply({ success: 0, error: 'Not today' }))
      render(<EditorBeta user={{ title: 'root' }} />)
      expect(await screen.findByText('Not today')).toHaveClass('error-message')
    })
  })

  describe('preview functionality', () => {
    it('shows preview by default without API call', async () => {
      render(<DraftEditor data={mockData} />)

      // Preview should be visible by default
      expect(screen.getByRole('button', { name: /Hide Preview/i })).toBeInTheDocument()
      expect(screen.getByText('Preview', { selector: 'h3' })).toBeInTheDocument()

      // Should NOT have called the preview API (client-side rendering)
      expect(global.fetch).not.toHaveBeenCalledWith(
        '/api/drafts/preview',
        expect.anything()
      )
    })

    it('toggles preview pane visibility', async () => {
      render(<DraftEditor data={mockData} />)

      // Preview should be visible initially
      expect(screen.getByText('Preview', { selector: 'h3' })).toBeInTheDocument()

      // Click Hide Preview button
      const hidePreviewButton = screen.getByRole('button', { name: 'Hide Preview' })
      fireEvent.click(hidePreviewButton)

      // Preview should be hidden
      expect(screen.queryByText('Preview', { selector: 'h3' })).not.toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'Preview' })).toBeInTheDocument()
    })
  })


  describe('edit mode toggle', () => {
    it('renders Rich/HTML slider toggle', () => {
      render(<DraftEditor data={mockData} />)

      // Should show both Rich and HTML options in the toggle
      expect(screen.getByText('Rich')).toBeInTheDocument()
      expect(screen.getByText('HTML')).toBeInTheDocument()
    })

    it('switches to HTML editing mode when toggle is clicked', () => {
      render(<DraftEditor data={mockData} />)

      // Click the toggle (it's the container div with class e2-mode-toggle)
      const toggle = screen.getByText('Rich').parentElement
      fireEvent.click(toggle)

      // Should show HTML editing hint
      expect(screen.getByText(/Editing raw HTML/)).toBeInTheDocument()
    })

    it('switches back to rich text mode', () => {
      render(<DraftEditor data={mockData} />)

      // Switch to HTML mode
      const toggle = screen.getByText('Rich').parentElement
      fireEvent.click(toggle)

      // Should show HTML mode indicator
      expect(screen.getByText(/Editing raw HTML/)).toBeInTheDocument()

      // Switch back to rich mode
      fireEvent.click(toggle)

      // HTML mode indicator should be gone
      expect(screen.queryByText(/Editing raw HTML/)).not.toBeInTheDocument()
    })

    it('starts in HTML mode for someone who last used it', () => {
      render(<DraftEditor data={{ ...mockData, prefer_raw_html: 1 }} />)

      // Should start in HTML mode
      expect(screen.getByText(/Editing raw HTML/)).toBeInTheDocument()
    })

    it('saves preference when mode is toggled', () => {
      render(<DraftEditor data={mockData} />)

      const toggle = screen.getByText('Rich').parentElement
      fireEvent.click(toggle)

      // Should have called fetch to save preference
      expect(global.fetch).toHaveBeenCalledWith(
        '/api/preferences/set',
        expect.objectContaining({
          method: 'POST',
          body: JSON.stringify({ tiptap_editor_raw: 1 })
        })
      )
    })
  })

  describe('status management', () => {
    it('allows changing publication status', () => {
      render(<DraftEditor data={mockData} />)

      const statusSelect = screen.getByRole('combobox')
      fireEvent.change(statusSelect, { target: { value: 'review' } })

      expect(statusSelect.value).toBe('review')
    })
  })

  describe('title editing', () => {
    it('updates title when input changes', () => {
      render(<DraftEditor data={mockData} />)

      const titleInput = screen.getByPlaceholderText('Enter draft title...')
      fireEvent.change(titleInput, { target: { value: 'My New Title' } })

      expect(screen.getByDisplayValue('My New Title')).toBeInTheDocument()
    })
  })

  describe('new draft functionality', () => {
    it('clears editor when New Draft is clicked', () => {
      const dataWithDrafts = {
        ...mockData,
        drafts: [
          {
            node_id: 123,
            title: 'Existing Draft',
            status: 'private',
            doctext: '<p>Content</p>',
            createtime: '2025-01-15',
          },
        ],
      }

      render(<DraftEditor data={dataWithDrafts} />)

      // First select a draft
      fireEvent.click(screen.getByText('Existing Draft'))
      expect(screen.getByDisplayValue('Existing Draft')).toBeInTheDocument()

      // Click New Draft
      fireEvent.click(screen.getByRole('button', { name: '+ New Draft' }))

      // Title should be cleared
      expect(screen.queryByDisplayValue('Existing Draft')).not.toBeInTheDocument()
      expect(screen.getByPlaceholderText('Enter draft title...')).toHaveValue('')

      // Button should change back to Create Draft
      expect(screen.getByRole('button', { name: 'Create Draft' })).toBeInTheDocument()
    })
  })

  describe('edge cases', () => {
    it('handles missing data gracefully', () => {
      const { container } = render(<DraftEditor data={{}} />)
      expect(container).toBeTruthy()
    })

    it('handles null drafts array gracefully', () => {
      const dataWithNullDrafts = {
        ...mockData,
        drafts: null,
      }

      // Should not throw and should show empty state
      render(<DraftEditor data={dataWithNullDrafts} />)
      expect(screen.getByText('No drafts yet. Your drafts will appear here.')).toBeInTheDocument()
    })

    it('offers the four statuses an author can choose', () => {
      render(<DraftEditor data={mockData} />)
      expect([...screen.getByRole('combobox').options].map((o) => o.value)).toEqual(['private', 'shared', 'findable', 'review'])
    })
  })

  describe('deleting a draft', () => {
    const drafts = [{ node_id: 123, title: 'Doomed', status: 'private', doctext: '', createtime: '2025-01-15' }]
    const ask = () => fireEvent.click(screen.getByTitle('Delete draft'))
    const press = (name) => fireEvent.click(within(document.querySelector('.editor-beta-modal')).getByRole('button', { name }))

    it.each([
      ["the server's reason", async () => ({ json: async () => ({ success: 0, error: 'Not yours' }) }), 'Failed to delete draft: Not yours'],
      ['a network failure', async () => { throw new Error('offline') }, 'Failed to delete draft. Please try again.'],
    ])('shows %s where it was asked, and can try again', async (_, answer, text) => {
      jest.spyOn(console, 'error').mockImplementation(() => {})
      render(<DraftEditor data={{ ...mockData, drafts }} />)
      global.fetch.mockImplementationOnce(answer)
      ask()
      press('Delete')
      expect(await screen.findByRole('alert')).toHaveTextContent(text)
      press('Cancel')
      expect(screen.getByText('Doomed')).toBeInTheDocument()

      ask()
      expect(screen.queryByRole('alert')).toBeNull() // the last try's reason is gone
      press('Delete')
      await waitFor(() => expect(screen.queryByText('Doomed')).toBeNull())
      expect(screen.queryByText('Delete Draft?')).toBeNull()
      console.error.mockRestore()
    })
  })
})
