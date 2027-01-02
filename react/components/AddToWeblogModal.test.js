import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import AddToWeblogModal, { AddToWeblogButton } from './AddToWeblogModal'

const member = { node_id: 5, title: 'normaluser1', guest: false }
const groups = [
  { node_id: 101, title: 'edev', ify_display: '' },
  { node_id: 102, title: 'The Gods', ify_display: 'gods' },
]

// A fetch that answers only when the test says so, to see what shows before the answer
const pendingFetch = () => {
  let answer
  global.fetch = jest.fn(() => new Promise((resolve) => {
    answer = (body) => resolve({ ok: true, json: () => Promise.resolve(body) })
  }))
  return (body) => act(async () => { answer(body) })
}

const EMPTY = /No usergroups available/

describe('AddToWeblogModal', () => {
  afterEach(() => { delete global.fetch })

  it('paints Loading on its very first render, before any fetch starts (#4690)', () => {
    // Effects don't run in a server render, so this is the frame the browser paints first
    // (render() from Testing Library runs effects before you can look)
    global.TextEncoder = global.TextEncoder || require('util').TextEncoder // jsdom lacks it
    global.fetch = jest.fn()
    let html
    jest.isolateModules(() => {
      jest.doMock('./Modal', () => ({ children }) => children) // a server render has no portals
      const { createElement } = require('react')
      const { renderToStaticMarkup } = require('react-dom/server')
      const Fresh = require('./AddToWeblogModal').default
      html = renderToStaticMarkup(createElement(Fresh, { nodeId: 1, nodeTitle: 'A node', user: member, isOpen: true, onClose: () => {} }))
    })
    jest.dontMock('./Modal')
    expect(html).toContain('Loading usergroups...')
    expect(html).not.toMatch(EMPTY)
  })

  it('shows Loading, not "no usergroups", until the list arrives', async () => {
    const respond = pendingFetch()
    render(<AddToWeblogModal nodeId={1} nodeTitle="A node" user={member} isOpen onClose={() => {}} />)

    expect(screen.getByText('Loading usergroups...')).toBeInTheDocument()
    expect(screen.queryByText(EMPTY)).not.toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledWith('/api/weblog/available', expect.anything())

    await respond({ success: 1, groups })
    expect(screen.queryByText('Loading usergroups...')).not.toBeInTheDocument()
    expect(screen.getByRole('option', { name: 'edev' })).toBeInTheDocument()
    expect(screen.getByRole('option', { name: 'gods (The Gods)' })).toBeInTheDocument()
  })

  it('says there are no usergroups only once the server says so', async () => {
    const respond = pendingFetch()
    render(<AddToWeblogModal nodeId={1} nodeTitle="A node" user={member} isOpen onClose={() => {}} />)
    expect(screen.queryByText(EMPTY)).not.toBeInTheDocument()

    await respond({ success: 1, groups: [] })
    expect(screen.getByText(EMPTY)).toBeInTheDocument()
  })

  it('says the list could not be loaded instead of claiming there are no usergroups', async () => {
    const respond = pendingFetch()
    render(<AddToWeblogModal nodeId={1} nodeTitle="A node" user={member} isOpen onClose={() => {}} />)

    await respond({ success: 0, error: 'something went wrong' })
    expect(screen.getByText(/couldn't be loaded/)).toBeInTheDocument()
    expect(screen.queryByText(EMPTY)).not.toBeInTheDocument()
    expect(screen.queryByText('Loading usergroups...')).not.toBeInTheDocument()
  })

  it('opened from the button, shows Loading first', async () => {
    const respond = pendingFetch()
    render(<AddToWeblogButton nodeId={1} nodeTitle="A node" user={member} />)
    expect(global.fetch).not.toHaveBeenCalled()

    fireEvent.click(screen.getByRole('button', { name: /Add to Page/ }))
    expect(screen.getByText('Loading usergroups...')).toBeInTheDocument()
    expect(screen.queryByText(EMPTY)).not.toBeInTheDocument()

    await respond({ success: 1, groups })
    expect(screen.getByRole('option', { name: 'edev' })).toBeInTheDocument()
  })

  it('is not offered to guests', () => {
    global.fetch = jest.fn()
    render(<AddToWeblogButton nodeId={1} nodeTitle="A node" user={{ guest: true }} />)
    expect(screen.queryByRole('button', { name: /Add to Page/ })).not.toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })
})
