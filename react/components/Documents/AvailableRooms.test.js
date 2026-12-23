import React from 'react'
import { render } from '@testing-library/react'
import AvailableRooms from './AvailableRooms'
import fixture from '../../__fixtures__/pagestate/available_rooms.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('AvailableRooms (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<AvailableRooms data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<AvailableRooms data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page sends a state, the words live here (#4781)
describe('AvailableRooms states', () => {
  it.each([
    ['no_room_type', 'Room nodetype not found'],
  ])('%s', (state, text) => {
    const { container } = render(<AvailableRooms data={{ state }} user={{}} />)
    expect(container.textContent).toBe(text)
  })
})

describe('AvailableRooms quip', () => {
  const text = (roll) => {
    const spy = jest.spyOn(Math, 'random').mockReturnValue(roll)
    const { container } = render(<AvailableRooms data={{ rooms: [] }} />)
    spy.mockRestore()
    return container.querySelector('.available-rooms__quip')
  }
  it('is one of six, picked at random', () => {
    expect(text(0).textContent).toBe('Yeah, yeah, get a room...')
    expect(text(0.2).textContent).toBe("I'll take door number three...")
    expect(text(0.4).textContent).toBe("Hey, that's a llama back there!")
    expect(text(0.5).textContent).toBe('Three doors, down, on your right, just past Political Asylum')
    expect(text(0.7).textContent).toBe("They can't ALL be locked!?")
    expect(text(0.99).textContent).toBe('Why be so stuffed up in a room? Go outside!')
  })
  it('links the places it names', () => {
    expect(text(0.99).querySelector('a')).toHaveTextContent('Go outside')
  })
  it('stays put when the page redraws', () => {
    const { container, rerender } = render(<AvailableRooms data={{ rooms: [] }} />)
    const first = container.querySelector('.available-rooms__quip').textContent
    for (let i = 0; i < 10; i++) rerender(<AvailableRooms data={{ rooms: [] }} />)
    expect(container.querySelector('.available-rooms__quip').textContent).toBe(first)
  })
})
