import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Draft from './Draft'
import { answerDialog } from '../../test-utils'
import { loadWriteupEditor } from '../LazyWriteupEditor'

// Heavy descendants — none of these are under test here, mock them out so
// we can focus on Draft.js's own toolbar behavior (specifically Mark Reviewed,
// issue 'review feature' / Part 2).
jest.mock('../WriteupDisplay', () => function MockWriteupDisplay() { return <div data-testid="writeup-display" /> })
jest.mock('../InlineWriteupEditor', () => function MockInlineEditor({ draftAuthor }) {
  return <div data-testid="inline-editor" data-draft-author={draftAuthor ?? ''} />
})
jest.mock('./PublishModal', () => function MockPublishModal() { return null })
jest.mock('../DraftAdminModal', () => function MockDraftAdminModal() { return null })
jest.mock('../LinkNode', () => function MockLinkNode({ title }) { return <span>{title}</span> })

// The editor is downloaded when needed; have it here, so it shows at once
beforeAll(() => loadWriteupEditor())

describe('Draft - Mark Reviewed button', () => {
  const baseDraft = {
    node_id: 5001,
    title: 'a draft in review',
    author: { node_id: 100, title: 'someauthor' },
    is_author: false,
    can_edit: true,
    publication_status: 'review',
    doctext: 'hello world',
    createtime: '2026-05-28 10:00:00'
  }

  const editorUser = { node_id: 200, is_editor: true, is_admin: false }
  const plainUser  = { node_id: 200, is_editor: false, is_admin: false }
  const authorViewer = { node_id: 100, is_editor: false, is_admin: false }

  beforeEach(() => {
    jest.clearAllMocks()
  })

  afterEach(() => {
    delete global.fetch
  })

  it('renders the Mark Reviewed button when viewer is an editor and draft is in review', () => {
    render(<Draft data={{ draft: baseDraft, user: editorUser }} />)
    expect(screen.getByRole('button', { name: /mark reviewed/i })).toBeInTheDocument()
  })

  it('styles the Mark Reviewed button as an e2-action-chip', () => {
    render(<Draft data={{ draft: baseDraft, user: editorUser }} />)
    expect(screen.getByRole('button', { name: /mark reviewed/i })).toHaveClass('e2-action-chip')
  })

  it('styles all author-visible draft toolbar buttons as e2-action-chips', () => {
    // is_author=true author viewing their own private draft → edit/publish/delete
    const ownDraft = { ...baseDraft, is_author: true, publication_status: 'private' }
    render(<Draft data={{ draft: ownDraft, user: { ...editorUser, node_id: 100 } }} />)
    const edit    = screen.getByRole('button', { name: /edit/i })
    const publish = screen.getByRole('button', { name: /publish/i })
    const remove  = screen.getByRole('button', { name: /delete/i })
    expect(edit).toHaveClass('e2-action-chip')
    expect(publish).toHaveClass('e2-action-chip')
    expect(remove).toHaveClass('e2-action-chip')
  })

  it('hides the Mark Reviewed button for non-editor viewers', () => {
    render(<Draft data={{ draft: baseDraft, user: plainUser }} />)
    expect(screen.queryByRole('button', { name: /mark reviewed/i })).not.toBeInTheDocument()
  })

  it('prints no stray "0" when the role flags arrive as numbers', () => {
    const numericUser = { node_id: 100, is_editor: 0, is_admin: 0 }
    for (const status of ['removed', 'review']) {
      const { container, unmount } = render(
        <Draft data={{ draft: { ...baseDraft, is_author: true, publication_status: status }, user: numericUser }} />
      )
      const bareText = [...container.querySelectorAll('*')]
        .flatMap((el) => [...el.childNodes])
        .filter((n) => n.nodeType === 3 && n.textContent.trim() === '0')
      expect(bareText).toHaveLength(0)
      unmount()
    }
  })

  it('hides the Mark Reviewed button when draft is not in review (e.g. private)', () => {
    render(<Draft data={{ draft: { ...baseDraft, publication_status: 'private' }, user: editorUser }} />)
    expect(screen.queryByRole('button', { name: /mark reviewed/i })).not.toBeInTheDocument()
  })

  it('still shows the button even if the editor is also the author (review-by-self is allowed)', () => {
    // The button gate is "isEditor && in review". An editor reviewing their own
    // draft is unusual but not blocked — gate it on the API side instead.
    render(<Draft data={{ draft: { ...baseDraft, is_author: true }, user: { ...editorUser, node_id: 100 } }} />)
    expect(screen.getByRole('button', { name: /mark reviewed/i })).toBeInTheDocument()
  })

  it('POSTs to /api/drafts/:id/mark_reviewed and hides itself on success', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: () => Promise.resolve({ success: true, status: 'private', message: 'Draft marked reviewed' })
    })

    render(<Draft data={{ draft: baseDraft, user: editorUser }} />)
    fireEvent.click(screen.getByRole('button', { name: /mark reviewed/i }))

    await waitFor(() => {
      expect(global.fetch).toHaveBeenCalledWith(
        '/api/drafts/5001/mark_reviewed',
        expect.objectContaining({ method: 'POST' })
      )
    })

    // After success, button drops out of the toolbar (because effectiveStatus moves to 'private')
    await waitFor(() => {
      expect(screen.queryByRole('button', { name: /mark reviewed/i })).not.toBeInTheDocument()
    })
  })

  it('shows an error and keeps the button when the API fails', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: false,
      json: () => Promise.resolve({ success: 0, error: 'permission_denied', message: 'nope' })
    })

    render(<Draft data={{ draft: baseDraft, user: editorUser }} />)
    fireEvent.click(screen.getByRole('button', { name: /mark reviewed/i }))

    await waitFor(() => {
      expect(screen.getByText(/Error: nope/i)).toBeInTheDocument()
    })
    expect(screen.getByRole('button', { name: /mark reviewed/i })).toBeInTheDocument()
  })

  it('handles network errors gracefully', async () => {
    global.fetch = jest.fn().mockRejectedValue(new Error('offline'))

    render(<Draft data={{ draft: baseDraft, user: editorUser }} />)
    fireEvent.click(screen.getByRole('button', { name: /mark reviewed/i }))

    await waitFor(() => {
      expect(screen.getByText(/Error: offline/i)).toBeInTheDocument()
    })
  })
})

describe('Draft - collaborators (#4760)', () => {
  const sharedDraft = {
    node_id: 5002,
    title: 'a shared draft',
    author: { node_id: 100, title: 'alice' },
    is_author: false,
    can_edit: true,
    publication_status: 'shared',
    collaborators: 'bob',
    doctext: 'hello world',
    createtime: '2026-05-28 10:00:00'
  }
  const bob = { node_id: 200, title: 'bob', is_editor: false, is_admin: false }

  it('offers a collaborator Edit, but not Publish or Delete', () => {
    render(<Draft data={{ draft: sharedDraft, user: bob }} />)
    expect(screen.getByRole('button', { name: /edit/i })).toHaveAttribute('title', "Edit alice's draft")
    expect(screen.queryByRole('button', { name: /publish/i })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /delete/i })).not.toBeInTheDocument()
  })

  it("opens the editor on the author's draft, naming the author", () => {
    render(<Draft data={{ draft: sharedDraft, user: bob }} />)
    fireEvent.click(screen.getByRole('button', { name: /edit/i }))
    expect(screen.getByTestId('inline-editor')).toHaveAttribute('data-draft-author', 'alice')
  })

  it('opens the editor as their own draft for the author', () => {
    render(<Draft data={{ draft: { ...sharedDraft, is_author: true }, user: { ...bob, node_id: 100 } }} />)
    fireEvent.click(screen.getByRole('button', { name: /edit/i }))
    expect(screen.getByTestId('inline-editor')).toHaveAttribute('data-draft-author', '')
  })

  it('offers no Edit to a reader who may not edit', () => {
    render(<Draft data={{ draft: { ...sharedDraft, can_edit: false }, user: bob }} />)
    expect(screen.queryByRole('button', { name: /edit/i })).not.toBeInTheDocument()
  })
})

describe('Draft - while a request is out', () => {
  const draft = {
    node_id: 5003,
    title: 'my draft',
    author: { node_id: 100, title: 'alice' },
    is_author: true,
    can_edit: true,
    publication_status: 'review',
    doctext: 'hello world',
    createtime: '2026-05-28 10:00:00'
  }
  const editor = { node_id: 100, title: 'alice', is_editor: true, is_admin: false }

  afterEach(() => {
    delete global.fetch
    jest.restoreAllMocks()
  })

  it.each([
    [/delete/i, /deleting/i],
    [/mark reviewed/i, /marking/i]
  ])('%s shows a wheel, then the error, and comes back', async (label, busyLabel) => {
    let answer
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    render(<Draft data={{ draft, user: editor }} />)
    fireEvent.click(screen.getByRole('button', { name: label }))
    if (screen.queryByRole('dialog')) answerDialog('Delete')

    const busy = await screen.findByRole('button', { name: busyLabel })
    expect(busy).toBeDisabled()
    expect(busy.querySelector('.fa-spin')).toBeInTheDocument()

    answer({ json: () => Promise.resolve({ success: 0, error: 'not today' }) })
    expect(await screen.findByText(/not today/)).toBeInTheDocument()
    const back = screen.getByRole('button', { name: label })
    expect(back).toBeEnabled()
    expect(back.querySelector('.fa-spin')).toBeNull()
  })

  it('deletes nothing until confirmed', async () => {
    window.location = { href: 'here' }
    global.fetch = jest.fn(async () => ({ json: async () => ({ success: 1 }) }))
    render(<Draft data={{ draft, user: editor }} />)
    fireEvent.click(screen.getByRole('button', { name: /delete/i }))
    expect(screen.getByRole('dialog')).toHaveTextContent('Are you sure you want to permanently delete this draft?')
    answerDialog('Cancel')
    expect(global.fetch).not.toHaveBeenCalled()

    fireEvent.click(screen.getByRole('button', { name: /delete/i }))
    answerDialog('Delete')
    await waitFor(() => expect(window.location.href).toBe('/node/superdoc/Drafts'))
    expect(global.fetch.mock.calls.map(([url, o]) => [o.method, url])).toEqual([['DELETE', '/api/drafts/5003']])
  })
})
