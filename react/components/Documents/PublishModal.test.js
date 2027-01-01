import React from 'react'
import { render, screen, fireEvent, waitFor, act } from '@testing-library/react'
import '@testing-library/jest-dom'

// Import the component to test internal parseDraftTitle function
// We'll test it via the component's behavior

// Mock the hooks
jest.mock('../../hooks/usePublishDraft', () => ({
  useWriteuptypes: jest.fn(() => ({
    writeuptypes: [
      { node_id: 1, title: 'thing' },
      { node_id: 2, title: 'idea' },
      { node_id: 3, title: 'person' }
    ],
    selectedWriteuptypeId: 1,
    setSelectedWriteuptypeId: jest.fn()
  })),
  useSetParentE2node: jest.fn(() => ({
    setParentE2node: jest.fn(),
    loading: false,
    error: null
  })),
  usePublishDraft: jest.fn(() => ({
    publishDraft: jest.fn(),
    publishing: false,
    error: null,
    setError: jest.fn()
  })),
  // canpublishas (#4354): default to no options (the common case).
  usePublishAsOptions: jest.fn(() => ({
    options: [],
    publishAs: '',
    setPublishAs: jest.fn()
  }))
}))

// Mock fetch for autocomplete
global.fetch = jest.fn(() =>
  Promise.resolve({
    json: () => Promise.resolve({ success: true, results: [] })
  })
)

import PublishModal from './PublishModal'
import {
  useWriteuptypes,
  useSetParentE2node,
  usePublishDraft,
  usePublishAsOptions
} from '../../hooks/usePublishDraft'

describe('PublishModal', () => {
  beforeEach(() => {
    jest.clearAllMocks()
    // Reset useWriteuptypes mock to default state
    useWriteuptypes.mockReturnValue({
      writeuptypes: [
        { node_id: 1, title: 'thing' },
        { node_id: 2, title: 'idea' },
        { node_id: 3, title: 'person' }
      ],
      selectedWriteuptypeId: 1,
      setSelectedWriteuptypeId: jest.fn()
    })
    // Reset publish-as options to "no options" default
    usePublishAsOptions.mockReturnValue({
      options: [],
      publishAs: '',
      setPublishAs: jest.fn()
    })
  })

  describe('parseDraftTitle behavior', () => {
    it('pre-fills e2node title without writeuptype suffix for unpublished writeup', () => {
      // Draft title: "good poetry (thing)" - should extract "good poetry"
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'good poetry (thing)' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(input.value).toBe('good poetry')
    })

    it('pre-fills full title when no writeuptype suffix present', () => {
      // New draft without writeuptype suffix
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'my new draft' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(input.value).toBe('my new draft')
    })

    it('handles titles with parentheses that are not writeuptypes', () => {
      // Title with parentheses that are part of the content
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'something (with parens) in middle' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // Should extract everything before the last parenthetical
      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(input.value).toBe('something (with parens) in middle')
    })

    it('extracts writeuptype from title and triggers selection', async () => {
      const setSelectedWriteuptypeId = jest.fn()
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: null, // Initially null
        setSelectedWriteuptypeId
      })

      render(
        <PublishModal
          draft={{ node_id: 123, title: 'test node (idea)' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // Wait for the useEffect to fire
      await waitFor(() => {
        expect(setSelectedWriteuptypeId).toHaveBeenCalledWith(2) // idea's node_id
      })
    })

    it('overrides default "thing" selection when title contains different writeuptype', async () => {
      // This tests the race condition fix: useWriteuptypes defaults to 'thing',
      // but if the draft title contains a different writeuptype (like 'how-to'),
      // the component should still set the correct type
      const setSelectedWriteuptypeId = jest.fn()
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 5, title: 'how-to' },
          { node_id: 6, title: 'poetry' }
        ],
        selectedWriteuptypeId: 1, // Already defaulted to 'thing' (simulating race condition)
        setSelectedWriteuptypeId
      })

      render(
        <PublishModal
          draft={{ node_id: 456, title: 'quick brown fox (how-to)' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // Should override the 'thing' default with 'how-to' from the title
      await waitFor(() => {
        expect(setSelectedWriteuptypeId).toHaveBeenCalledWith(5) // howto's node_id
      })
    })

    it('handles empty draft title', () => {
      render(
        <PublishModal
          draft={{ node_id: 123, title: '' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(input.value).toBe('')
    })

    it('handles undefined draft', () => {
      render(
        <PublishModal
          draft={undefined}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(input.value).toBe('')
    })
  })

  describe('modal behavior', () => {
    it('renders the modal with correct title', () => {
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Test Draft' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      expect(screen.getByText('Publish Draft')).toBeInTheDocument()
      expect(screen.getByText(/Publishing as:/)).toBeInTheDocument()
    })

    it('calls onClose when Close button is clicked', () => {
      const onClose = jest.fn()
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Test Draft' }}
          onSuccess={jest.fn()}
          onClose={onClose}
        />
      )

      fireEvent.click(screen.getByText('Close'))
      expect(onClose).toHaveBeenCalled()
    })

    it('calls onClose when Cancel button is clicked', () => {
      const onClose = jest.fn()
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Test Draft' }}
          onSuccess={jest.fn()}
          onClose={onClose}
        />
      )

      fireEvent.click(screen.getByText('Cancel'))
      expect(onClose).toHaveBeenCalled()
    })

    it('shows writeuptype dropdown with options', () => {
      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Test Draft' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      expect(screen.getByText('thing')).toBeInTheDocument()
      expect(screen.getByText('idea')).toBeInTheDocument()
      expect(screen.getByText('person')).toBeInTheDocument()
    })

    it('shows dynamic title preview with e2node title and writeup type', () => {
      // Reset mock to ensure clean state
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: 1,
        setSelectedWriteuptypeId: jest.fn()
      })

      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Test Draft' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // The title preview should show e2node title with selected writeup type
      // Default selectedWriteuptypeId is 1 (thing), and input pre-fills with "Test Draft"
      expect(screen.getByText('Test Draft (thing)')).toBeInTheDocument()
    })

    it('updates title preview when e2node title input changes', () => {
      // Reset mock to ensure clean state
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: 1,
        setSelectedWriteuptypeId: jest.fn()
      })

      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Original' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      fireEvent.change(input, { target: { value: 'New Title' } })

      // Title preview should show updated e2node title with writeup type
      expect(screen.getByText('New Title (thing)')).toBeInTheDocument()
    })

    it('updates title preview when writeup type changes', () => {
      const setSelectedWriteuptypeId = jest.fn()

      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: 1,
        setSelectedWriteuptypeId
      })

      const { rerender } = render(
        <PublishModal
          draft={{ node_id: 123, title: 'My Node' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // Initially shows "My Node (thing)"
      expect(screen.getByText('My Node (thing)')).toBeInTheDocument()

      // Change writeup type to idea
      const select = screen.getByRole('combobox')
      fireEvent.change(select, { target: { value: '2' } })

      // Verify setSelectedWriteuptypeId was called
      expect(setSelectedWriteuptypeId).toHaveBeenCalledWith(2)

      // Update mock to reflect new selection
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: 2,
        setSelectedWriteuptypeId
      })

      // Rerender with updated state
      rerender(
        <PublishModal
          draft={{ node_id: 123, title: 'My Node' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      // Now should show "My Node (idea)"
      expect(screen.getByText('My Node (idea)')).toBeInTheDocument()
    })

    it('shows draft title as fallback when e2node input is empty', () => {
      // Reset mock to ensure clean state
      useWriteuptypes.mockReturnValue({
        writeuptypes: [
          { node_id: 1, title: 'thing' },
          { node_id: 2, title: 'idea' },
          { node_id: 3, title: 'person' }
        ],
        selectedWriteuptypeId: 1,
        setSelectedWriteuptypeId: jest.fn()
      })

      render(
        <PublishModal
          draft={{ node_id: 123, title: 'Fallback Title' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      const input = screen.getByPlaceholderText(/enter the e2node title/i)
      fireEvent.change(input, { target: { value: '' } })

      // When input is empty, should fall back to showing draft title
      expect(screen.getByText('Fallback Title')).toBeInTheDocument()
    })
  })

  // canpublishas (#4354): the "Publish as another user" picker. The fetch of
  // /api/drafts/publishas_options is owned by usePublishAsOptions (mocked here);
  // this block pins the PublishModal wiring + payload contract.
  describe('publish-as picker (canpublishas)', () => {
    const CEDE_WARNING =
      /cede your copyright and lose\s+all control over your writeup/i

    it('renders no picker when the user has no publish-as options', () => {
      usePublishAsOptions.mockReturnValue({
        options: [],
        publishAs: '',
        setPublishAs: jest.fn()
      })

      render(
        <PublishModal draft={{ node_id: 1, title: 'X' }} onSuccess={jest.fn()} onClose={jest.fn()} />
      )

      expect(screen.queryByText('Publish as:')).toBeNull()
      expect(screen.queryByText(CEDE_WARNING)).toBeNull()
    })

    it('populates the picker from the options endpoint', () => {
      usePublishAsOptions.mockReturnValue({
        options: [
          { title: 'everyone', node_id: 919 },
          { title: 'Webster 1913', node_id: 923 }
        ],
        publishAs: '',
        setPublishAs: jest.fn()
      })

      render(
        <PublishModal draft={{ node_id: 1, title: 'X' }} onSuccess={jest.fn()} onClose={jest.fn()} />
      )

      expect(screen.getByText('Publish as:')).toBeInTheDocument()
      const select = screen.getByRole('combobox', { name: /publish as/i })
      const optionTexts = Array.from(select.options).map((o) => o.textContent)
      expect(optionTexts).toEqual(['(yourself)', 'everyone', 'Webster 1913'])
    })

    it('shows the cede-copyright warning only when a non-self account is chosen', () => {
      const options = [{ title: 'everyone', node_id: 919 }]

      // Default (yourself) -> no warning
      usePublishAsOptions.mockReturnValue({ options, publishAs: '', setPublishAs: jest.fn() })
      const { rerender } = render(
        <PublishModal draft={{ node_id: 1, title: 'X' }} onSuccess={jest.fn()} onClose={jest.fn()} />
      )
      expect(screen.queryByText(CEDE_WARNING)).toBeNull()

      // Non-self account selected -> warning
      usePublishAsOptions.mockReturnValue({
        options,
        publishAs: 'everyone',
        setPublishAs: jest.fn()
      })
      rerender(
        <PublishModal draft={{ node_id: 1, title: 'X' }} onSuccess={jest.fn()} onClose={jest.fn()} />
      )
      expect(screen.getByText(CEDE_WARNING)).toBeInTheDocument()
    })

    it('passes the chosen account title to publishDraft (publish_as set)', async () => {
      const publishDraft = jest.fn().mockResolvedValue({ success: true })
      usePublishDraft.mockReturnValue({
        publishDraft,
        publishing: false,
        error: null,
        setError: jest.fn()
      })
      useSetParentE2node.mockReturnValue({
        setParentE2node: jest
          .fn()
          .mockResolvedValue({ success: true, e2node: { node_id: 555 } }),
        loading: false,
        error: null
      })
      usePublishAsOptions.mockReturnValue({
        options: [{ title: 'everyone', node_id: 919 }],
        publishAs: 'everyone',
        setPublishAs: jest.fn()
      })

      render(
        <PublishModal
          draft={{ node_id: 1, title: 'My Node (thing)' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      fireEvent.click(screen.getByRole('button', { name: /^publish$/i }))

      await waitFor(() => expect(publishDraft).toHaveBeenCalled())
      expect(publishDraft.mock.calls[0][0]).toMatchObject({ publishAs: 'everyone' })
    })

    it('passes an empty publishAs (publish as yourself) by default', async () => {
      const publishDraft = jest.fn().mockResolvedValue({ success: true })
      usePublishDraft.mockReturnValue({
        publishDraft,
        publishing: false,
        error: null,
        setError: jest.fn()
      })
      useSetParentE2node.mockReturnValue({
        setParentE2node: jest
          .fn()
          .mockResolvedValue({ success: true, e2node: { node_id: 555 } }),
        loading: false,
        error: null
      })
      // default options mock -> publishAs: ''

      render(
        <PublishModal
          draft={{ node_id: 1, title: 'My Node (thing)' }}
          onSuccess={jest.fn()}
          onClose={jest.fn()}
        />
      )

      fireEvent.click(screen.getByRole('button', { name: /^publish$/i }))

      await waitFor(() => expect(publishDraft).toHaveBeenCalled())
      expect(publishDraft.mock.calls[0][0]).toMatchObject({ publishAs: '' })
    })
  })

  describe('what the form starts with (#4940)', () => {
    const TYPES = [{ node_id: 1, title: 'thing' }, { node_id: 2, title: 'idea' }, { node_id: 9, title: 'log' }]
    const open = (title, hideByDefault = false) => {
      const setSelectedWriteuptypeId = jest.fn()
      useWriteuptypes.mockReturnValue({ writeuptypes: TYPES, selectedWriteuptypeId: 1, setSelectedWriteuptypeId, hideByDefault })
      render(<PublishModal draft={{ node_id: 123, title }} onSuccess={jest.fn()} onClose={jest.fn()} />)
      return { setType: setSelectedWriteuptypeId, hide: document.querySelector('.publish-modal-checkbox'), type: document.querySelector('.publish-modal select') }
    }

    it('a daylog is a log, hidden from New Writeups', () => {
      const { setType, hide } = open('December 22, 2026')
      expect(setType).toHaveBeenLastCalledWith(9)
      expect(hide).toBeChecked()
      fireEvent.click(hide)
      expect(hide).not.toBeChecked()
    })

    it('anything else is a thing, shown', () => {
      const { setType, hide } = open('good poetry')
      expect(setType).toHaveBeenLastCalledWith(1)
      expect(hide).not.toBeChecked()
    })

    it('follows the title until the author picks a type', () => {
      const { setType, type } = open('good poetry')
      const title = screen.getByPlaceholderText(/enter the e2node title/i)
      fireEvent.change(title, { target: { value: 'December 22, 2026' } })
      expect(setType).toHaveBeenLastCalledWith(9)
      fireEvent.change(type, { target: { value: '2' } })
      fireEvent.change(title, { target: { value: 'poetry' } })
      expect(setType).toHaveBeenLastCalledWith(2)
    })

    it('starts hidden when the server says to', () => {
      expect(open('good poetry', true).hide).toBeChecked()
      expect(useWriteuptypes).toHaveBeenLastCalledWith({ draftId: 123 })
    })
  })

  describe('title suggestions', () => {
    const titles = [{ node_id: 5, title: 'poetry' }, { node_id: 6, title: 'poetry slam' }]
    beforeEach(() => {
      jest.useFakeTimers()
      global.fetch.mockResolvedValue({ json: async () => ({ success: 1, results: titles }) })
    })
    afterEach(() => { jest.useRealTimers() })

    const type = async (text) => {
      render(<PublishModal draft={{ node_id: 123, title: 'untitled' }} onSuccess={jest.fn()} onClose={jest.fn()} />)
      const title = screen.getByPlaceholderText(/enter the e2node title/i)
      expect(global.fetch).not.toHaveBeenCalled() // the draft's own title isn't searched for
      fireEvent.focus(title)
      fireEvent.change(title, { target: { value: text } })
      await act(async () => { jest.advanceTimersByTime(300) })
      return title
    }

    it('lists the e2nodes with that in their title, and takes the one picked', async () => {
      const title = await type('poetry')
      expect(global.fetch.mock.calls[0][0]).toBe('/api/node_search?q=poetry&scope=e2nodes&limit=5')
      fireEvent.click(screen.getByText('poetry slam'))
      expect(title).toHaveValue('poetry slam')
      expect(screen.queryByText('poetry')).toBeNull()
    })

    it('Enter closes the list first, and publishes when there is none', async () => {
      const setParentE2node = jest.fn().mockResolvedValue({ success: false })
      useSetParentE2node.mockReturnValue({ setParentE2node, loading: false, error: null })
      const title = await type('poetry')
      fireEvent.keyDown(title, { key: 'Enter' })
      expect(screen.queryByText('poetry slam')).toBeNull()
      expect(setParentE2node).not.toHaveBeenCalled()
      await act(async () => { fireEvent.keyDown(title, { key: 'Enter' }) })
      expect(setParentE2node).toHaveBeenCalledWith(123, 'poetry', null, '')
    })

    it('goes when the title is left', async () => {
      const title = await type('poetry')
      fireEvent.blur(title, { relatedTarget: screen.getByRole('button', { name: 'Close' }) })
      expect(screen.queryByText('poetry slam')).toBeNull()
    })
  })
})
