import React from 'react'
import { render, fireEvent, waitFor } from '@testing-library/react'
import { mockPage } from '../../test-utils'
import FeedEdb from './FeedEdb'

const post = jest.fn()
const show = async (answer) => {
  mockPage('/api/feed_edb', { success: 1, ...answer }, post)
  const view = render(<FeedEdb user={{ admin: true }} />)
  await waitFor(() => expect(view.container.textContent).toMatch(/borged count: \d/))
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

describe('FeedEdb: who sees it', () => {
  it('shows admins their count and the choices', async () => {
    const { container } = await show({ current_count: 3 })
    expect(container.textContent).toMatch(/current borged count:\s*3/i)
    expect(container.textContent).toContain('numborgings = ( -100, -10, -2, -1, 0, 1, 2, 5, 10, 25, 50, 100 );')
  })

  it.each([[{ admin: false }], [undefined]])('sends %p away, and asks for nothing', (user) => {
    mockPage('/api/feed_edb', { success: 1, current_count: 3 }, post)
    const { container } = render(<FeedEdb user={user} />)
    expect(container.textContent).toBe("You narrowly escape EDB's mouth.")
    expect(post).not.toHaveBeenCalled()
  })

  it("shows the API's reason when it refuses", async () => {
    mockPage('/api/feed_edb', { success: 0, error: 'Admins only' }, post)
    const { container } = render(<FeedEdb user={{ admin: true }} />)
    await waitFor(() => expect(container.textContent).toBe('Admins only'))
  })
})

// #4390 → API: the borg action now POSTs to /api/feed_edb/borg (was a ?numborgings= page
// reload that mutated inside the page controller) and updates inline.
describe('FeedEdb — borg action drives the API', () => {
  const adminData = { current_count: 0 }

  it('POSTs the chosen count to /api/feed_edb/borg and shows the result', async () => {
    (post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, message: 'Simulating being borged 5 times.', current_count: 5 }),
    }))
    const { container, getByRole } = await show(adminData)
    fireEvent.click(getByRole('button', { name: '5' }))
    await waitFor(() => expect(container.textContent).toMatch(/borged 5 times/i))
    expect(post).toHaveBeenCalledWith('/api/feed_edb/borg', expect.objectContaining({
      method: 'POST',
      body: JSON.stringify({ numborgings: 5 }),
    }))
    // count updates from the response, not a reload
    expect(container.textContent).toMatch(/current borged count:\s*5/i)
  })

  it('renders an initial count of 0 as "0", not blank', async () => {
    const { container } = await show({ current_count: 0 })
    const countP = container.querySelector('.feed-edb > p')
    expect(countP.textContent.replace(/\s+/g, ' ').trim()).toBe('Your current borged count: 0')
  })

  it('renders a cleared count (unborg -> 0) as "0", not blank', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, message: 'Unborged.', current_count: 0 }),
    })
    const { container, getByRole } = await show({ current_count: 5 })
    fireEvent.click(getByRole('button', { name: '0' }))
    await waitFor(() => expect(container.textContent).toMatch(/unborged/i))
    const clearedCountP = container.querySelector('.feed-edb > p')
    expect(clearedCountP.textContent.replace(/\s+/g, ' ').trim()).toBe('Your current borged count: 0')
  })

  it('surfaces an API error (e.g. non-admin) instead of crashing', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: 0, error: 'Admins only' }),
    })
    const { container, getByRole } = await show(adminData)
    fireEvent.click(getByRole('button', { name: '-1' }))
    await waitFor(() => expect(container.textContent).toMatch(/admins only/i))
  })
})
