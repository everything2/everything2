import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage, openAt } from '../../test-utils'
import Websterbless from './Websterbless'

const post = jest.fn()
const show = async (answer) => {
  mockPage('/api/websterbless', { success: 1, ...answer }, post)
  const view = render(<Websterbless />)
  await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

// Interaction coverage (#4451): the bless write moved to POST /api/websterbless/bless,
// so the component posts the blessings and renders the per-user results from the
// response (was a server-rendered POST-back).
describe('Websterbless interaction (#4451)', () => {
  afterEach(() => openAt())

  const authData = { type: 'websterbless', msg_count: 0, webster_id: 176726 }

  it('posts blessings to /api/websterbless/bless and renders results', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, results: [{ success: 1, message: 'User bob was given 3 GP' }] }),
    })
    await show(authData)
    fireEvent.change(screen.getAllByRole('textbox')[0], { target: { value: 'bob' } })
    fireEvent.click(screen.getByRole('button', { name: /websterbless/i }))
    await waitFor(() =>
      expect(post).toHaveBeenCalledWith('/api/websterbless/bless', expect.objectContaining({ method: 'POST' }))
    )
    await waitFor(() => expect(screen.getByText(/User bob was given 3 GP/)).toBeInTheDocument())
  })

  it('renders a per-user error from the API', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, results: [{ success: 0, error: "Couldn't find user: bob" }] }),
    })
    await show(authData)
    fireEvent.change(screen.getAllByRole('textbox')[0], { target: { value: 'bob' } })
    fireEvent.click(screen.getByRole('button', { name: /websterbless/i }))
    await waitFor(() => expect(screen.getByText(/Couldn't find user: bob/)).toBeInTheDocument())
  })

  it("shows the API's reason when it refuses, or Webster 1913 is missing", async () => {
    await show({ success: 0, error: 'Webster 1913 user not found in database.' })
    expect(screen.getByText(/Webster 1913 user not found/i)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('links Webster 1913 and counts their messages', async () => {
    await show({ msg_count: 12, webster_id: 176726 })
    expect(screen.getByRole('link', { name: '12' })).toHaveAttribute('href', '?node_id=176726&node=Message+Inbox&spy_user=Webster+1913')
  })

  // Prefill is client-owned (#4497): read off window.location, NOT shipped by the server.
  it('prefills the first username from the ?prefill_username URL hint', async () => {
    openAt('?prefill_username=webby')
    const { container } = await show(authData)
    expect(container.querySelector('[name="webbyblessUser0"]').value).toBe('webby') // first row prefilled
    expect(container.querySelector('[name="webbyblessUser1"]').value).toBe('')      // second row blank
  })

  it('leaves the username blank when there is no prefill_username in the URL', async () => {
    openAt('')
    const { container } = await show(authData)
    expect(container.querySelector('[name="webbyblessUser0"]').value).toBe('')
  })
})
