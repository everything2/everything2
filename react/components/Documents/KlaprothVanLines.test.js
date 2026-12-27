import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import KlaprothVanLines from './KlaprothVanLines'

describe('KlaprothVanLines moving writeups (#4938)', () => {
  const writeup = { node_id: 501, title: 'old home (thing)', author_id: 77, author_title: 'Mover' }
  const replies = (o = {}) => (url) => {
    const reply = [
      ['/api/users/lookup?', { success: 1, user_id: 77, username: 'Mover' }],
      ['old_writeup_id=501', { success: 1, data: { old_writeup: writeup, old_e2node: { node_id: 400, title: 'old home' } } }],
      ['new_e2node_id=new%20home', { success: 1, data: { new_e2node: { node_id: 600, title: 'new home' } } }],
      ['/api/writeup_reparent/reparent', { success: 1, results: [{ success: 1, writeup_id: 501, new_title: 'new home (thing)' }] }],
    ].find(([part]) => url.includes(part))
    return Promise.resolve({ ok: true, json: async () => ({ ...reply[1], ...(url.includes(o.url) ? o.reply : {}) }) })
  }
  const fill = (container) => {
    fireEvent.change(screen.getByPlaceholderText('Enter username'), { target: { value: 'mover' } })
    fireEvent.change(screen.getByPlaceholderText('One writeup ID per line'), { target: { value: '501' } })
    fireEvent.change(screen.getByPlaceholderText('One e2node title per line'), { target: { value: 'new home' } })
    fireEvent.submit(container.querySelector('form'))
  }
  const page = () => render(<KlaprothVanLines data={{ type: 'klaproth_van_lines' }} user={{ admin: true }} />)

  afterEach(() => { delete global.fetch })

  it('looks the author up, shows what will move and moves it', async () => {
    global.fetch = jest.fn(replies())
    const { container } = page()
    fill(container)

    await waitFor(() => expect(container).toHaveTextContent('old home (thing)'))
    expect(global.fetch.mock.calls[0][0]).toBe('/api/users/lookup?username=mover')
    expect(container).toHaveTextContent('new home')
    expect(container).toHaveTextContent('Mover')

    fireEvent.click(screen.getByRole('button', { name: 'Do it!' }))
    await waitFor(() => expect(global.fetch).toHaveBeenCalledWith('/api/writeup_reparent/reparent', expect.anything()))
    const move = global.fetch.mock.calls.find(([url]) => url === '/api/writeup_reparent/reparent')
    expect(JSON.parse(move[1].body)).toEqual({ new_e2node_id: 600, writeup_ids: [501] })
  })

  it("says so when there's no such user", async () => {
    global.fetch = jest.fn(replies({ url: 'lookup', reply: { success: 0 } }))
    const { container } = page()
    fill(container)
    await waitFor(() => expect(container).toHaveTextContent('User "mover" not found'))
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it("won't move someone else's writeup", async () => {
    global.fetch = jest.fn(replies({ url: 'lookup', reply: { user_id: 78, username: 'Other' } }))
    const { container } = page()
    fill(container)
    await waitFor(() => expect(container).toHaveTextContent('not by Other (author: Mover)'))
  })
})

describe('KlaprothVanLines for anyone but an admin', () => {
  it.each([[{ editor: true, admin: false }], [undefined]])('has no business with %j', (user) => {
    render(<KlaprothVanLines data={{ type: 'klaproth_van_lines' }} user={user} />)
    expect(screen.getByText('[Klaproth] has no business with you ... just now.')).toBeInTheDocument()
    expect(screen.queryByRole('textbox')).toBeNull()
  })
})
