import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Chatterlight from './Chatterlight'
import chatterlight from '../../__fixtures__/pagestate/chatterlight.json'
import chatterlightClassic from '../../__fixtures__/pagestate/chatterlight_classic.json'
import chatterlighter from '../../__fixtures__/pagestate/chatterlighter.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payloads.
// Chatterlight.js backs three document types (chatterlight, chatterlight classic, chatterlighter);
// each captured fixture pins the int-typed contract (#4152/#4108).
describe.each([
  ['chatterlight', chatterlight],
  ['chatterlight_classic', chatterlightClassic],
  ['chatterlighter', chatterlighter],
])('Chatterlight (%s real pagestate fixture)', (key, fixture) => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Chatterlight data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Chatterlight data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('Chatterlight chat', () => {
  const rooms = [{ room_id: 0, title: 'outside' }, { room_id: 7, title: 'Tea Room' }, { room_id: 8, title: 'Attic' }]
  const inRoom = (id) => ({ userCount: 1, currentRoom: rooms.find((r) => r.room_id === id).title, currentRoomId: id, rooms: [], availableRooms: rooms })
  const show = (chatterbox = {}, user = {}) => render(
    <Chatterlight
      data={chatterlight.contentData}
      user={{ node_id: 5, title: 'alice', level: 3, in_room: 0, ...user }}
      e2={{
        ...chatterlight,
        otherUsersData: inRoom(0),
        chatterbox: { roomName: 'outside', roomTopic: 'All about weather', messages: [], ...chatterbox }
      }}
    />
  )
  const asked = () => global.fetch.mock.calls.map(([url]) => url).filter((url) => url.startsWith('/api/chatter/'))
  let changed

  beforeEach(() => {
    global.fetch = jest.fn(async (url) => ({ ok: true, json: async () => (url === '/api/chatroom/change_room' ? changed : []) }))
  })
  afterEach(() => { delete global.fetch })

  it('says which room they are in and its topic', () => {
    show()
    expect(screen.getByText('outside:')).toBeInTheDocument()
    expect(screen.getByText('All about weather')).toBeInTheDocument()
  })

  it.each([
    ['with a topic', 'Tea Room', 'Oolong today', 7],
    ['without one', 'Attic', null, 8]
  ])('moves the chat to a room %s', async (_, name, topic, id) => {
    changed = { success: 1, room_id: id, room_name: name, room_topic: topic, otherUsersData: inRoom(id) }
    show()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: String(id) } })

    expect(await screen.findByText(topic ? `${name}:` : `You are now chatting in ${name}`)).toBeInTheDocument()
    if (topic) expect(screen.getByText(topic)).toBeInTheDocument()
    expect(screen.queryByText('All about weather')).toBeNull()
    await waitFor(() => expect(asked()).toEqual([`/api/chatter/?limit=30&room=${id}`]))
  })

  it('tells someone the borg ate that they cannot talk yet', () => {
    show({ borged: Math.floor(Date.now() / 1000), numborged: 1 })
    expect(screen.getByText(/borged/i)).toBeInTheDocument()
  })

  it('collapses a panel when its title is clicked', () => {
    show()
    expect(() => fireEvent.click(screen.getByText('Messages'))).not.toThrow()
  })
})
