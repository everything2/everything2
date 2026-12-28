import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import DraftAdminModal from './DraftAdminModal'

jest.mock('./LinkNode', () => function MockLinkNode({ title }) { return <span>{title}</span> })

describe('DraftAdminModal', () => {
  const draft = {
    node_id: 77,
    title: 'some e2node (idea)',
    publication_status: 'removed',
    author: { node_id: 1, title: 'alice' },
    parent_e2node: { node_id: 70, title: 'some e2node' }
  }
  const editor = { node_id: 2, title: 'ed', is_editor: true }

  afterEach(() => { delete global.fetch })

  it('shows a wheel while republishing, then the error, and the button comes back', async () => {
    let answer
    global.fetch = jest.fn((url) => (
      /republish/.test(url)
        ? new Promise((resolve) => { answer = resolve })
        : Promise.resolve({ ok: true, json: async () => ({ success: true, writeuptypes: [{ node_id: 5, title: 'idea' }] }) })
    ))
    render(<DraftAdminModal draft={draft} user={editor} isOpen onClose={() => {}} />)
    await screen.findByRole('option', { name: 'idea' })
    fireEvent.click(screen.getByRole('button', { name: 'Republish writeup' }))

    const busy = await screen.findByRole('button', { name: 'Republishing...' })
    expect(busy).toBeDisabled()
    expect(busy.querySelector('.fa-spin')).toBeInTheDocument()

    answer({ ok: true, json: async () => ({ success: 0, error: 'not today' }) })
    expect(await screen.findByText('not today')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Republish writeup' })).toBeEnabled()
  })

  it('waits for the writeup types before it can republish', async () => {
    let load
    global.fetch = jest.fn(() => new Promise((resolve) => { load = resolve }))
    render(<DraftAdminModal draft={draft} user={editor} isOpen onClose={() => {}} />)
    const republish = screen.getByRole('button', { name: 'Republish writeup' })
    expect(republish).toBeDisabled()

    load({ ok: true, json: async () => ({ success: true, writeuptypes: [{ node_id: 5, title: 'idea' }] }) })
    await waitFor(() => expect(republish).toBeEnabled())
  })
})
