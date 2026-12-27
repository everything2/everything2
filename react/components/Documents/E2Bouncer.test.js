import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage, openAt } from '../../test-utils'
import E2Bouncer from './E2Bouncer'

const post = jest.fn()
const rooms = [{ node_id: 10, title: 'Political Asylum' }]
const show = async () => {
  mockPage('/api/bouncer/rooms', { success: 1, rooms }, post)
  const view = render(<E2Bouncer user={{ chanop: true }} />)
  await screen.findByRole('option', { name: 'Political Asylum' })
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

describe('E2Bouncer: who sees it', () => {
  it('gives a chanop the form, and every room to send people to or visit', async () => {
    const { container } = await show()
    expect(container.textContent).toContain('Nerf Borg')
    expect(container.textContent).not.toContain('Permission Denied')
    expect(screen.getAllByRole('option').map((option) => option.textContent)).toEqual(['outside', 'Political Asylum'])
    expect(screen.getByRole('link', { name: 'Political Asylum' })).toHaveAttribute('href', '/title/Political%20Asylum')
  })

  it.each([[{ chanop: false }], [undefined]])('turns away %p, and asks for nothing', (user) => {
    mockPage('/api/bouncer/rooms', { success: 1, rooms }, post)
    const { container } = render(<E2Bouncer user={user} />)
    expect(container.textContent).toContain('Permission Denied')
    expect(container.textContent).toContain('Channel Operators')
    expect(post).not.toHaveBeenCalled()
  })
})

// Interaction coverage: the bulk room-move posts to /api/bouncer.
describe('E2Bouncer interaction', () => {
  const usersBox = () => screen.getByPlaceholderText(/username1/)
  const move = () => fireEvent.click(screen.getByRole('button', { name: /move users/i }))

  it('blocks an empty submit with an error and no network call', async () => {
    await show()
    move()
    expect(screen.getByText(/enter at least one username/i)).toBeInTheDocument()
    expect(post).not.toHaveBeenCalled()
  })

  it('starts with the member in ?borguser=, and a quip', async () => {
    openAt('?borguser=normaluser1')
    const { container } = await show()
    expect(usersBox()).toHaveValue('normaluser1')
    expect(container.textContent).toMatch(/get a room|door number three|a llama|Three doors|be locked|so stuffed up/)
    openAt()
  })

  it('posts the parsed usernames + selected room and renders the moved list', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: true, room_title: 'Political Asylum', moved: ['alice'] }),
    })
    await show()
    fireEvent.change(usersBox(), { target: { value: 'alice\n\n' } })
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'Political Asylum' } })
    move()

    await waitFor(() => expect(post).toHaveBeenCalledWith('/api/bouncer', expect.objectContaining({ method: 'POST' })))
    const body = JSON.parse(post.mock.calls[0][1].body)
    expect(body).toEqual({ usernames: ['alice'], room_title: 'Political Asylum' })

    await waitFor(() => expect(screen.getByRole('link', { name: 'alice' })).toBeInTheDocument())
    // usernames cleared on success
    expect(usersBox()).toHaveValue('')
  })

  it('surfaces not-found users returned by the API', async () => {
    post.mockResolvedValue({
      ok: true,
      json: async () => ({ success: true, room_title: 'outside', moved: [], not_found: ['ghost'] }),
    })
    await show()
    fireEvent.change(usersBox(), { target: { value: 'ghost' } })
    move()
    await waitFor(() => expect(screen.getByText(/does not exist/i)).toBeInTheDocument())
    // the not-found entry names the missing user
    expect(screen.getByRole('heading', { name: /users not found/i })).toBeInTheDocument()
  })
})
