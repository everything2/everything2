import React from 'react'
import { render, screen, waitFor, fireEvent } from '@testing-library/react'
import PageActions from './PageActions'

jest.mock('./AddToCategoryModal', () => ({ AddToCategoryButton: () => null }))
jest.mock('./AddToWeblogModal', () => ({ AddToWeblogButton: () => null }))

// The Editor Cool button: only the editor who cooled a node can uncool it (#4930).
describe('PageActions editor cool', () => {
  const status = (body) => {
    global.fetch = jest.fn((url) => Promise.resolve({
      json: () => Promise.resolve(url.endsWith('/status') ? body : { success: 1, action: 'uncooled', edcooled: 0 }),
    }))
  }

  beforeEach(() => {
    window.e2 = { user: { editor: 1 }, node: { node_id: 42, type: 'e2node', can_bookmark: false } }
  })
  afterEach(() => {
    delete window.e2
    delete global.fetch
  })

  const button = () => screen.getByRole('button', { name: /Editor Cool|Cooled/ })

  it('offers an editor cool on a node nobody has cooled', async () => {
    status({ success: 1, edcooled: 0 })
    render(<PageActions />)
    await waitFor(() => expect(button()).not.toBeDisabled())
    expect(button()).toHaveAttribute('title', 'Add editor cool (endorsement)')
  })

  it("can't be uncooled by an editor who didn't cool it, and says who did", async () => {
    status({ success: 1, edcooled: 1, can_uncool: 0, edcooled_by: { node_id: 7, title: 'someeditor' } })
    render(<PageActions />)
    await waitFor(() => expect(button()).toHaveTextContent('Cooled'))
    expect(button()).toBeDisabled()
    expect(button()).toHaveAttribute('title', 'Editor cooled by someeditor')
  })

  it('lets the editor who cooled it uncool it', async () => {
    status({ success: 1, edcooled: 1, can_uncool: 1, edcooled_by: { node_id: 7, title: 'me' } })
    render(<PageActions />)
    await waitFor(() => expect(button()).not.toBeDisabled())
    expect(button()).toHaveAttribute('title', 'Remove editor cool')
    fireEvent.click(button())
    await waitFor(() => expect(button()).toHaveTextContent('Editor Cool'))
    expect(global.fetch).toHaveBeenCalledWith('/api/cool/edcool/42', expect.objectContaining({ method: 'POST' }))
  })

  it.each([
    ['editor cool', 'e2node', { editor: 1 }, false, /Editor Cool/, 'Failed to toggle editor cool: Not today'],
    ['bookmark', 'e2node', {}, true, /Bookmark/, 'Failed to toggle bookmark: Not today'],
  ])('says why a %s was refused, until the next try', async (_, type, user, can_bookmark, name, text) => {
    window.e2 = { user, node: { node_id: 42, type, can_bookmark } }
    let answer = { success: 0, error: 'Not today' }
    global.fetch = jest.fn(async (url) => ({ json: async () => (url.endsWith('/status') ? { success: 1 } : answer) }))
    jest.spyOn(console, 'error').mockImplementation(() => {})
    render(<PageActions />)
    const control = screen.getByRole('button', { name })
    await waitFor(() => expect(control).toBeEnabled())
    fireEvent.click(control)
    expect(await screen.findByRole('alert')).toHaveTextContent(text)
    await waitFor(() => expect(control).toBeEnabled())
    expect(control).toHaveTextContent(name)

    answer = { success: 1, edcooled: 1, can_uncool: 1, bookmarked: true }
    fireEvent.click(control)
    await waitFor(() => expect(control).toHaveTextContent(/Cooled|Bookmarked/))
    expect(screen.queryByRole('alert')).toBeNull()
    console.error.mockRestore()
  })
})
