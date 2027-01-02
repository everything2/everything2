import React from 'react'
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react'
import E2NodeToolsModal from './E2NodeToolsModal'

// Mock react-modal
jest.mock('react-modal', () => {
  return function MockModal({ isOpen, children, contentLabel }) {
    if (!isOpen) return null
    return (
      <div data-testid="modal" aria-label={contentLabel}>
        {children}
      </div>
    )
  }
})

// Mock react-icons
jest.mock('react-icons/fa', () => ({
  FaTools: () => <span data-testid="icon-tools">tools</span>,
  FaTimes: () => <span data-testid="icon-times">x</span>,
  FaLink: () => <span data-testid="icon-link">link</span>,
  FaSort: () => <span data-testid="icon-sort">sort</span>,
  FaEdit: () => <span data-testid="icon-edit">edit</span>,
  FaLock: () => <span data-testid="icon-lock">lock</span>,
  FaUnlink: () => <span data-testid="icon-unlink">unlink</span>
}))

// Mock @dnd-kit modules to avoid complex drag-and-drop testing
jest.mock('@dnd-kit/core', () => ({
  DndContext: ({ children }) => <div data-testid="dnd-context">{children}</div>,
  closestCenter: jest.fn(),
  KeyboardSensor: jest.fn(),
  PointerSensor: jest.fn(),
  useSensor: jest.fn(),
  useSensors: jest.fn(() => [])
}))

jest.mock('@dnd-kit/sortable', () => ({
  arrayMove: jest.fn((arr) => arr),
  SortableContext: ({ children }) => <div data-testid="sortable-context">{children}</div>,
  sortableKeyboardCoordinates: jest.fn(),
  useSortable: jest.fn(() => ({
    attributes: {},
    listeners: {},
    setNodeRef: jest.fn(),
    transform: null,
    transition: null,
    isDragging: false
  })),
  verticalListSortingStrategy: jest.fn()
}))

jest.mock('@dnd-kit/utilities', () => ({
  CSS: { Transform: { toString: jest.fn() } }
}))

// Mock fetch for API calls
global.fetch = jest.fn()

describe('E2NodeToolsModal', () => {
  const mockE2Node = {
    node_id: 123,
    title: 'Test Node',
    firmlinks: [],
    group: []
  }

  const mockEditor = {
    node_id: 456,
    title: 'editoruser',
    editor: true
  }

  const mockNonEditor = {
    node_id: 789,
    title: 'regularuser',
    editor: false
  }

  const mockOnClose = jest.fn()

  beforeEach(() => {
    jest.clearAllMocks()
    fetch.mockClear()
  })

  describe('access control', () => {
    it('returns null for non-editor users', () => {
      const { container } = render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockNonEditor}
        />
      )

      expect(container).toBeEmptyDOMElement()
    })

    it('renders modal for editor users', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(screen.getByTestId('modal')).toBeInTheDocument()
    })

    it('returns null when modal is closed', () => {
      const { container } = render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={false}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(container).toBeEmptyDOMElement()
    })
  })

  describe('modal content', () => {
    it('displays the node title', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(screen.getByText('Test Node')).toBeInTheDocument()
    })

    it('displays modal header with title', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(screen.getByText('Editor Tools')).toBeInTheDocument()
    })

    it('has close button', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      const closeButton = screen.getByLabelText('Close')
      expect(closeButton).toBeInTheDocument()
    })
  })

  describe('tool menu', () => {
    it('displays all tool menu items', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      // Firmlink appears in both menu and submit button - check menu has it
      const menuNav = screen.getByRole('navigation')
      expect(menuNav).toHaveTextContent('Firmlink')
      expect(screen.getByText('Trim Softlinks')).toBeInTheDocument()
      expect(screen.getByText('Order & Repair')).toBeInTheDocument()
      expect(screen.getByText('Title Change')).toBeInTheDocument()
      expect(screen.getByText('Node Lock')).toBeInTheDocument()
    })

    it('starts with Firmlink tool selected', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      // Firmlink panel should show by default
      expect(screen.getByText('Create Firmlink')).toBeInTheDocument()
    })

    it('switches to Title Change panel on click', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Title Change'))

      expect(screen.getByText('Change Title')).toBeInTheDocument()
    })

    it('switches to Node Lock panel on click', () => {
      fetch.mockResolvedValueOnce({
        json: () => Promise.resolve({ success: true, lock: null })
      })

      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Node Lock'))

      expect(screen.getByText('Node Lock', { selector: 'h3' })).toBeInTheDocument()
    })
  })

  describe('Node Lock panel', () => {
    const open = () => {
      render(<E2NodeToolsModal e2node={mockE2Node} isOpen onClose={mockOnClose} user={mockEditor} />)
      fireEvent.click(screen.getByText('Node Lock'))
    }

    it.each([
      ['there is no answer', () => fetch.mockRejectedValueOnce(new TypeError('Failed to fetch'))],
      ['it is refused', () => fetch.mockResolvedValueOnce({ json: async () => ({ success: 0, error: 'no' }) })]
    ])("doesn't say it's unlocked when %s", async (_, answer) => {
      answer()
      open()
      expect(await screen.findByRole('alert')).toHaveTextContent("couldn't be looked up")
      expect(screen.queryByRole('button', { name: 'Lock Node' })).not.toBeInTheDocument()
    })

    it('offers to lock one that is unlocked', async () => {
      fetch.mockResolvedValueOnce({ json: async () => ({ success: 1, locked: 0 }) })
      open()
      expect(await screen.findByRole('button', { name: 'Lock Node' })).toBeInTheDocument()
    })
  })

  describe('Firmlink panel', () => {
    it('displays firmlink form', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(screen.getByLabelText('Firmlink node to:')).toBeInTheDocument()
      expect(screen.getByLabelText('With (optional) following text:')).toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'Firmlink' })).toBeInTheDocument()
    })

    it('submits firmlink form', async () => {
      fetch.mockResolvedValueOnce({
        json: () => Promise.resolve({ success: true, message: 'Firmlink created', firmlinks: [] })
      })

      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.change(screen.getByLabelText('Firmlink node to:'), {
        target: { value: 'Target Node' }
      })
      fireEvent.click(screen.getByRole('button', { name: 'Firmlink' }))

      await waitFor(() => {
        expect(fetch).toHaveBeenCalledWith(
          '/api/e2node/123/firmlink',
          expect.objectContaining({
            method: 'POST',
            body: JSON.stringify({ to_node: 'Target Node', note_text: '' })
          })
        )
      })
    })

    it('displays existing firmlinks', () => {
      const e2nodeWithFirmlinks = {
        ...mockE2Node,
        firmlinks: [
          { node_id: 100, title: 'Linked Node', note_text: 'See also' }
        ]
      }

      render(
        <E2NodeToolsModal
          e2node={e2nodeWithFirmlinks}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      expect(screen.getByText('Existing Firmlinks')).toBeInTheDocument()
      expect(screen.getByText('Linked Node')).toBeInTheDocument()
    })
  })

  describe("editing a firmlink's note", () => {
    const node = {
      ...mockE2Node,
      firmlinks: [{ node_id: 5, title: 'Broth', note_text: 'see allso' }, { node_id: 6, title: 'Stock' }]
    }
    const answer = (body) => fetch.mockResolvedValueOnce({ json: async () => body })
    const modal = () => <E2NodeToolsModal e2node={node} isOpen onClose={mockOnClose} user={mockEditor} />
    const edit = (title) => fireEvent.click(screen.getByRole('button', { name: `Edit the note for ${title}` }))
    const field = (title) => screen.getByLabelText(`Note for ${title}:`)

    it('saves the note, which is still there when the tool is opened again', async () => {
      answer({ success: 1, message: 'Note saved for Broth', firmlinks: [{ node_id: 5, title: 'Broth', note_text: 'see also' }, { node_id: 6, title: 'Stock' }] })
      render(modal())
      edit('Broth')
      expect(field('Broth')).toHaveValue('see allso')
      expect(field('Broth')).toHaveFocus()
      fireEvent.change(field('Broth'), { target: { value: 'see also' } })
      fireEvent.click(screen.getByRole('button', { name: 'Save' }))

      expect(await screen.findByText('Note saved for Broth')).toBeInTheDocument()
      const [url, sent] = fetch.mock.calls[0]
      expect([sent.method, url, JSON.parse(sent.body)]).toEqual(['PUT', '/api/e2node/123/firmlink/5', { note_text: 'see also' }])
      expect(screen.queryByLabelText('Note for Broth:')).not.toBeInTheDocument()

      fireEvent.click(screen.getByText('Node Lock'))
      fireEvent.click(screen.getByText('Firmlink'))
      expect(screen.getByText('see also')).toBeInTheDocument()
      expect(screen.queryByText('see allso')).not.toBeInTheDocument()
    })

    it('keeps what was typed when it could not be saved', async () => {
      answer({ success: 0, error: 'Link is gone' })
      render(modal())
      edit('Stock')
      expect(field('Stock')).toHaveValue('')
      fireEvent.change(field('Stock'), { target: { value: 'for later' } })
      fireEvent.click(screen.getByRole('button', { name: 'Save' }))
      expect(await screen.findByText('Link is gone')).toBeInTheDocument()
      expect(field('Stock')).toHaveValue('for later')
    })

    it('changes nothing when cancelled', () => {
      render(modal())
      edit('Broth')
      fireEvent.change(field('Broth'), { target: { value: 'oops' } })
      fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
      expect(screen.getByText('see allso')).toBeInTheDocument()
      expect(fetch).not.toHaveBeenCalled()
    })
  })

  describe('Title Change panel', () => {
    it('displays current title', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Title Change'))

      expect(screen.getByText('Current title:')).toBeInTheDocument()
      expect(screen.getByDisplayValue('Test Node')).toBeInTheDocument()
    })

    it('shows warning about renaming', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Title Change'))

      expect(screen.getByText(/Changing the node title will rename all writeups/)).toBeInTheDocument()
    })

    it('validates same title', async () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Title Change'))
      fireEvent.click(screen.getByRole('button', { name: 'Rename' }))

      await waitFor(() => {
        expect(screen.getByText('New title is the same as current title')).toBeInTheDocument()
      })
    })
  })

  describe('Order & Repair panel', () => {
    it('shows message when no writeups', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Order & Repair'))

      // Check for partial message since it spans multiple elements
      expect(screen.getByText(/has no writeups/)).toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'Repair Node' })).toBeInTheDocument()
    })

    it('shows writeups when available', () => {
      const e2nodeWithWriteups = {
        ...mockE2Node,
        group: [
          { node_id: 1, author: { title: 'Author1' }, writeuptype: { title: 'thing' }, reputation: 5 },
          { node_id: 2, author: { title: 'Author2' }, writeuptype: { title: 'idea' }, reputation: 10 }
        ]
      }

      render(
        <E2NodeToolsModal
          e2node={e2nodeWithWriteups}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByText('Order & Repair'))

      expect(screen.getByText('Author1')).toBeInTheDocument()
      expect(screen.getByText('Author2')).toBeInTheDocument()
    })

    it('fetches the writeups the page left out, so a reorder lists every one', async () => {
      // The editor's own settings hid one writeup: the page sent hidden_count, not the writeup
      const e2nodeWithHidden = {
        ...mockE2Node,
        hidden_count: 1,
        group: [{ node_id: 1, author: { title: 'Author1' }, writeuptype: { title: 'thing' } }]
      }
      fetch.mockResolvedValueOnce({
        ok: true,
        json: () => Promise.resolve({
          success: 1,
          group: [
            { node_id: 1, author: { title: 'Author1' }, writeuptype: { title: 'thing' } },
            { node_id: 2, author: { title: 'HiddenAuthor' }, writeuptype: { title: 'idea' } }
          ]
        })
      })

      render(
        <E2NodeToolsModal e2node={e2nodeWithHidden} isOpen={true} onClose={mockOnClose} user={mockEditor} />
      )
      fireEvent.click(screen.getByText('Order & Repair'))

      expect(await screen.findByText('HiddenAuthor')).toBeInTheDocument()
      expect(fetch).toHaveBeenCalledWith('/api/e2node/123/writeups', expect.anything())
    })

    it('shows the order the server saved, and passes it on', async () => {
      const onReorder = jest.fn()
      const saved = { success: 1, message: 'Writeup order reset to default', writeup_ids: [2, 1], orderlock_user: 0 }
      fetch.mockResolvedValueOnce({ ok: true, json: () => Promise.resolve(saved) })
      const group = [
        { node_id: 1, author: { title: 'Author1' }, writeuptype: { title: 'thing' } },
        { node_id: 2, author: { title: 'Author2' }, writeuptype: { title: 'idea' } }
      ]
      render(
        <E2NodeToolsModal e2node={{ ...mockE2Node, group }} isOpen={true} onClose={mockOnClose} user={mockEditor} onReorder={onReorder} />
      )
      fireEvent.click(screen.getByText('Order & Repair'))
      const listed = () => screen.getAllByText(/^Author\d$/).map((el) => el.textContent)
      expect(listed()).toEqual(['Author1', 'Author2'])
      fireEvent.click(screen.getByRole('button', { name: 'Reset to Default' }))
      expect(await screen.findByText('Writeup order reset to default')).toBeInTheDocument()
      expect(listed()).toEqual(['Author2', 'Author1'])
      expect(onReorder).toHaveBeenCalledWith(saved)
    })
  })

  describe('close behavior', () => {
    it('calls onClose when close button clicked', () => {
      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={mockEditor}
        />
      )

      fireEvent.click(screen.getByLabelText('Close'))

      expect(mockOnClose).toHaveBeenCalled()
    })
  })

  describe('editor flag handling', () => {
    it('works with editor property', () => {
      const userWithEditor = { ...mockNonEditor, editor: true }

      render(
        <E2NodeToolsModal
          e2node={mockE2Node}
          isOpen={true}
          onClose={mockOnClose}
          user={userWithEditor}
        />
      )

      expect(screen.getByTestId('modal')).toBeInTheDocument()
    })
  })

  describe('confirmations', () => {
    const editor = { editor: true }
    const node = { node_id: 77, title: 'Soup', firmlinks: [{ node_id: 5, title: 'Broth', note_text: 'see also' }] }
    const asked = () => screen.getByLabelText(/^(Remove Firmlink|Delete Softlinks)$/)
    const press = (box, name) => fireEvent.click(within(box).getByRole('button', { name }))
    const sent = () => fetch.mock.calls.filter(([, o]) => o.method !== 'GET').map(([url, o]) => [o.method, url, ...(o.body ? [JSON.parse(o.body)] : [])])

    it('removes a firmlink only once confirmed, and says why it could not', async () => {
      fetch.mockResolvedValueOnce({ json: async () => ({ success: 0, error: 'Link is gone' }) })
      render(<E2NodeToolsModal e2node={node} isOpen onClose={jest.fn()} user={editor} />)
      fireEvent.click(screen.getByText('Remove'))
      expect(asked()).toHaveTextContent('Remove firmlink to "Broth" (see also)?')
      press(asked(), 'Cancel')
      expect(sent()).toEqual([])

      fireEvent.click(screen.getByText('Remove'))
      press(asked(), 'Remove')
      expect(await screen.findByText('Link is gone')).toBeInTheDocument()
      expect(sent()).toEqual([['DELETE', '/api/e2node/77/firmlink/5']])
      expect(screen.getByText('Broth')).toBeInTheDocument()
    })

    it('deletes the picked softlinks only once confirmed', async () => {
      const links = [{ node_id: 8, title: 'Spoon', hits: 3 }, { node_id: 9, title: 'Ladle', hits: 1 }]
      fetch.mockImplementation(async (_, o) => ({ json: async () => (o.method === 'POST' ? { success: 1, softlinks: [], message: 'Deleted 2' } : { success: 1, softlinks: links }) }))
      render(<E2NodeToolsModal e2node={node} isOpen onClose={jest.fn()} user={editor} />)
      fireEvent.click(screen.getByText('Trim Softlinks'))
      fireEvent.click(await screen.findByText('Select All'))
      fireEvent.click(screen.getByText('Delete Selected (2)'))
      expect(asked()).toHaveTextContent('Delete 2 selected softlinks?')
      press(asked(), 'Cancel')
      expect(sent()).toEqual([])
      expect(screen.getByText('Delete Selected (2)')).toBeEnabled()

      fireEvent.click(screen.getByText('Delete Selected (2)'))
      press(asked(), 'Delete')
      expect(await screen.findByText('Deleted 2')).toBeInTheDocument()
      expect(sent()).toEqual([['POST', '/api/e2node/77/softlinks', { delete_ids: [8, 9] }]])
    })
  })
})
