import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import Room from './Room'
import fixture from '../../__fixtures__/pagestate/room.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Room (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Room data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Room data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Admins lock a room with POST /api/chatroom/lock_room (#4779)
describe('Room locking', () => {
  const page = ({ admin = 1, ...o } = {}, room = {}) => render(
    <Room data={{ ...fixture.contentData, can_enter: 1, entered: 1, ...o, room: { ...fixture.contentData.room, ...room } }} user={{ admin }} />
  )
  const answer = (status, body) => Promise.resolve({ ok: status === 200, status, json: async () => body })
  const id = fixture.contentData.room.node_id
  const body = (n) => JSON.parse(global.fetch.mock.calls[n][1].body)
  const click = (name) => fireEvent.click(screen.getByRole('button', { name }))

  afterEach(() => { delete global.fetch })

  it('locks the room, then unlocks it', async () => {
    global.fetch = jest.fn()
      .mockReturnValueOnce(answer(200, { success: 1, room_id: id, roomlocked: 1 }))
      .mockReturnValueOnce(answer(200, { success: 1, room_id: id, roomlocked: 0 }))
    page()
    click('lock')
    expect(await screen.findByRole('button', { name: 'unlock' })).toBeInTheDocument()
    expect(global.fetch.mock.calls[0][0]).toBe('/api/chatroom/lock_room')
    expect(global.fetch.mock.calls[0][1].method).toBe('POST')
    expect(body(0)).toEqual({ room_id: id, locked: 1 })

    click('unlock')
    expect(await screen.findByRole('button', { name: 'lock' })).toBeInTheDocument()
    expect(body(1)).toEqual({ room_id: id, locked: 0 })
  })

  it('offers to unlock a room that is already locked', () => {
    page({}, { roomlocked: 1 })
    expect(screen.getByRole('button', { name: 'unlock' })).toBeInTheDocument()
  })

  it.each([
    ['refused', () => answer(403, { error: 'Administrator access required' }), 'Administrator access required'],
    ['refused with a 200', () => answer(200, { success: 0, error: 'Room not found' }), 'Room not found'],
    ['cut off', () => Promise.reject(new Error('offline')), 'Could not unlock the room: offline'],
  ])("says why, and doesn't claim the room changed, when the request is %s, and can try again", async (_, failure, text) => {
    global.fetch = jest.fn()
      .mockImplementationOnce(failure)
      .mockReturnValueOnce(answer(200, { success: 1, room_id: id, roomlocked: 0 }))
    page({}, { roomlocked: 1 })
    await act(async () => { click('unlock') })
    expect(screen.getByRole('alert')).toHaveTextContent(text)
    expect(screen.queryByRole('button', { name: 'lock' })).toBeNull()
    click('unlock')
    expect(await screen.findByRole('button', { name: 'lock' })).toBeInTheDocument()
    expect(body(1)).toEqual({ room_id: id, locked: 0 })
  })

  it('shows only admins the lock, and says whether you got in', () => {
    const { unmount } = page({ admin: 0 })
    expect(screen.queryByRole('button')).toBeNull()
    expect(screen.getByText('You walk into Valhalla')).toBeInTheDocument()
    unmount()
    page({ admin: 0, entered: 0 })
    expect(screen.getByText("You cannot go into Valhalla, I'm sorry.")).toBeInTheDocument()
  })
})
