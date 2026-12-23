import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import CreateRoom from './CreateRoom'
import fixture from '../../__fixtures__/pagestate/create_room.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('CreateRoom (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<CreateRoom data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<CreateRoom data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// POST /api/chatroom/create_room (Everything::API::chatroom::create_room). Its refusals carry
// only { error }: some with a 200, some still with a 4xx (#3768). Both must show the reason.
describe('CreateRoom submission', () => {
  const reply = (body, status = 200) => ({ ok: status < 400, status, json: async () => body })
  const created = (title) => reply({
    success: 1,
    message: 'Room created successfully',
    room_id: 555,
    room_title: title,
    room_name: title,
    room_topic: '',
    otherUsersData: { currentRoomId: 555, rooms: [] },
  })
  const allowed = { type: 'create_room', can_create: 1, is_suspended: 0, required_level: 5, user_level: 7 }
  const nameBox = () => screen.getByPlaceholderText('Enter room name...')
  const aboutBox = () => screen.getByPlaceholderText(/a few words about this room/i)
  const type = (box, value) => fireEvent.change(box, { target: { value } })
  const button = () => screen.getByRole('button', { name: 'Create Room' })

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('sends the trimmed name and description, links the new room and clears the form', async () => {
    global.fetch.mockResolvedValue(created('Tea & Biscuits'))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), '  Tea & Biscuits ')
    type(aboutBox(), ' Polite company only ')
    fireEvent.click(button())

    expect(await screen.findByText('Room Created!')).toBeInTheDocument()
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/chatroom/create_room')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ room_title: 'Tea & Biscuits', room_doctext: 'Polite company only' })
    expect(screen.getByRole('link', { name: 'Visit Tea & Biscuits' })).toHaveAttribute('href', '/title/Tea%20%26%20Biscuits')
    expect(nameBox()).toHaveValue('')
    expect(aboutBox()).toHaveValue('')
  })

  it('tells the Other Users list about the move', async () => {
    const heard = jest.fn()
    window.addEventListener('e2:otherUsersUpdate', heard)
    global.fetch.mockResolvedValue(created('Tea'))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), 'Tea')
    fireEvent.click(button())
    await waitFor(() => expect(heard).toHaveBeenCalledTimes(1))
    window.removeEventListener('e2:otherUsersUpdate', heard)
    expect(heard.mock.calls[0][0].detail.otherUsersData).toEqual({ currentRoomId: 555, rooms: [] })
  })

  it('sends an empty description when none is given', async () => {
    global.fetch.mockResolvedValue(created('Quiet'))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), 'Quiet')
    fireEvent.click(button())
    await screen.findByText('Room Created!')
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ room_title: 'Quiet', room_doctext: '' })
  })

  it.each([
    ['a blank name', '   ', 'Please enter a room name'],
    ['a name over 80 characters', 'x'.repeat(81), 'Room name must be 80 characters or less'],
  ])('sends nothing for %s', (_, name, text) => {
    render(<CreateRoom data={allowed} />)
    type(nameBox(), name)
    fireEvent.click(button())
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('accepts a name of exactly 80 characters', async () => {
    const name = 'x'.repeat(80)
    global.fetch.mockResolvedValue(created(name))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), name)
    expect(screen.getByText('80/80')).toBeInTheDocument()
    fireEvent.click(button())
    await screen.findByText('Room Created!')
    expect(JSON.parse(global.fetch.mock.calls[0][1].body).room_title).toBe(name)
  })

  it('locks the form while it works', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), 'Quiet')
    fireEvent.click(button())
    expect(screen.getByRole('button', { name: 'Creating...' })).toBeDisabled()
    expect(nameBox()).toBeDisabled()
    finish(created('Quiet'))
    await waitFor(() => expect(button()).toBeEnabled())
  })

  it.each([
    ['200', 200, 'A room with this title already exists'],
    ['400', 400, 'This room name is reserved and cannot be used'],
    ['403', 403, 'You have been suspended from creating new rooms'],
  ])("shows the server's reason for a refusal sent with a %s, and keeps what was typed", async (_, status, error) => {
    global.fetch.mockResolvedValue(reply({ error }, status))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), 'outside')
    type(aboutBox(), 'the garden')
    fireEvent.click(button())
    expect(await screen.findByText(error)).toBeInTheDocument()
    expect(screen.queryByText('Room Created!')).toBeNull()
    expect(nameBox()).toHaveValue('outside')
    expect(aboutBox()).toHaveValue('the garden')
    expect(button()).toBeEnabled()
  })

  it('reports a network failure and works on the next try', async () => {
    global.fetch.mockRejectedValueOnce(new Error('offline')).mockResolvedValueOnce(created('Quiet'))
    render(<CreateRoom data={allowed} />)
    type(nameBox(), 'Quiet')
    fireEvent.click(button())
    expect(await screen.findByText('Failed to create room: offline')).toBeInTheDocument()

    fireEvent.click(button())
    expect(await screen.findByText('Room Created!')).toBeInTheDocument()
    expect(screen.queryByText(/failed to create room/i)).toBeNull()
  })

  it('tells a member below the level what they need, with no form', () => {
    render(<CreateRoom data={{ ...allowed, can_create: 0, user_level: 2 }} />)
    expect(screen.getByText(/reach level 5 to create rooms/)).toHaveTextContent('Your current level is 2.')
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('tells a suspended member so, with no form', () => {
    render(<CreateRoom data={{ ...allowed, is_suspended: 1 }} />)
    expect(screen.getByText(/suspended from creating new rooms/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })
})
