import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage } from '../../test-utils'
import NodeTracker from './NodeTracker'

const post = jest.fn()
const show = async (answer) => {
  mockPage('/api/node_tracker', { success: 1, ...answer }, post)
  const view = render(<NodeTracker />)
  await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

// Interaction coverage (#4458): the "update" snapshot-save moved to POST
// /api/node_tracker/update, so the button fetches the refreshed payload and re-renders in
// place (was a full-page GET reload with ?update=1).
describe('NodeTracker interaction (#4458)', () => {

  const base = {
    last_update: '2020-01-01 00:00',
    stats: {},
    type_breakdown: [],
    published_nodes: [],
    removed_nodes: [],
    renamed_nodes: [],
    changed_nodes: [],
    has_changes: false,
  }

  it('Update posts to /api/node_tracker/update and refreshes last_update in place', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, last_update: '2026-07-03 12:00', stats: {}, has_changes: false }),
    })
    const { container } = await show(base)
    expect(container.textContent).toMatch(/2020-01-01 00:00/)
    fireEvent.click(screen.getByRole('button', { name: /update/i }))
    await waitFor(() =>
      expect(post).toHaveBeenCalledWith('/api/node_tracker/update', expect.objectContaining({ method: 'POST' }))
    )
    await waitFor(() => expect(container.textContent).toMatch(/2026-07-03 12:00/))
  })

  it('renders the static intro as real LinkNode links (not lifted E2 markup)', async () => {
    await show(base)
    // The [cow of doom] / [pbuh] / [kthejoker|me] E2 markup is now real anchors, with no
    // literal brackets leaking through.
    const cow = screen.getByRole('link', { name: 'cow of doom' })
    expect(cow).toHaveAttribute('href', '/title/cow of doom')
    expect(screen.getByRole('link', { name: 'me' })).toHaveAttribute('href', '/title/kthejoker')
    expect(screen.queryByText(/\[cow of doom\]|\[pbuh\]|\[kthejoker/)).toBeNull()
  })

  it('keeps the static intro after an update (merge, not replace)', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, last_update: 'x', stats: {}, has_changes: false }),
    })
    await show(base)
    fireEvent.click(screen.getByRole('button', { name: /update/i }))
    await waitFor(() => expect(post).toHaveBeenCalled())
    expect(screen.getByRole('link', { name: 'cow of doom' })).toBeInTheDocument()
  })
})

it("shows the API's reason when it refuses", async () => {
  const { container } = await show({ success: 0, error: 'You must be logged in to use the node tracker.' })
  expect(container).toHaveTextContent('You must be logged in to use the node tracker.')
  expect(screen.queryByRole('button')).toBeNull()
})

it('has the introduction up while the numbers load, and no Update yet', () => {
  global.fetch = jest.fn(() => new Promise(() => {}))
  const { container } = render(<NodeTracker />)
  expect(screen.getByRole('link', { name: 'cow of doom' })).toBeInTheDocument()
  expect(container).toHaveTextContent('Loading...')
  expect(container).not.toHaveTextContent('E2 USER INFO')
  expect(screen.queryByRole('button')).toBeNull()
  expect(global.fetch).toHaveBeenCalledTimes(1)
})
