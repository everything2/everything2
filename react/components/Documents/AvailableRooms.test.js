import React from 'react'
import { showPage } from '../../test-utils'
import AvailableRooms from './AvailableRooms'

const show = (answer) => showPage(<AvailableRooms />, '/api/chatroom/rooms', { success: 1, rooms: [], ...answer })

describe('AvailableRooms', () => {
  it('links each room', async () => {
    const { container } = await show({ rooms: [{ node_id: 11, title: 'Political Asylum' }, { node_id: 12, title: 'Tea & Biscuits' }] })
    const links = [...container.querySelectorAll('.available-rooms__list a')].map((a) => [a.getAttribute('href'), a.textContent])
    expect(links).toEqual([['/?node_id=11', 'Political Asylum'], ['/?node_id=12', 'Tea & Biscuits']])
  })
  it("says why it can't", async () => {
    const { container } = await show({ success: 0, error: 'Room nodetype not found' })
    expect(container.textContent).toBe('Room nodetype not found')
  })
})

describe('AvailableRooms quip', () => {
  const quip = async (roll) => {
    const spy = jest.spyOn(Math, 'random').mockReturnValue(roll)
    const { container } = await show()
    spy.mockRestore()
    return container.querySelector('.available-rooms__quip')
  }
  it.each([
    [0, 'Yeah, yeah, get a room...'],
    [0.2, "I'll take door number three..."],
    [0.4, "Hey, that's a llama back there!"],
    [0.5, 'Three doors, down, on your right, just past Political Asylum'],
    [0.7, "They can't ALL be locked!?"],
    [0.99, 'Why be so stuffed up in a room? Go outside!'],
  ])('is one of six, picked at random: %s', async (roll, text) => {
    expect((await quip(roll)).textContent).toBe(text)
  })
  it('links the places it names', async () => {
    expect((await quip(0.99)).querySelector('a')).toHaveTextContent('Go outside')
  })
  it('stays put when the page redraws', async () => {
    const { container, rerender } = await show()
    const first = container.querySelector('.available-rooms__quip').textContent
    for (let i = 0; i < 10; i++) rerender(<AvailableRooms />)
    expect(container.querySelector('.available-rooms__quip').textContent).toBe(first)
  })
})
