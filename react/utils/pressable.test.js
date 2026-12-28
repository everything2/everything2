import React from 'react'
import { render, screen, fireEvent, createEvent } from '@testing-library/react'
import { pressable } from './pressable'

describe('pressable', () => {
  it('works with a click, Enter and Space, and can be reached with Tab', () => {
    const onPress = jest.fn()
    render(<div {...pressable(onPress)}>Open</div>)
    const target = screen.getByRole('button', { name: 'Open' })
    expect(target.tabIndex).toBe(0)

    fireEvent.click(target)
    fireEvent.keyDown(target, { key: 'Enter' })
    fireEvent.keyDown(target, { key: ' ' })
    expect(onPress).toHaveBeenCalledTimes(3)
  })

  it('leaves other keys alone, and keeps Space from scrolling the page', () => {
    const onPress = jest.fn()
    render(<div {...pressable(onPress)}>Open</div>)
    const target = screen.getByRole('button')

    for (const [key, prevented] of [['Tab', false], ['a', false], [' ', true]]) {
      const event = createEvent.keyDown(target, { key })
      fireEvent(target, event)
      expect(event.defaultPrevented).toBe(prevented)
    }
    expect(onPress).toHaveBeenCalledTimes(1)
  })

  it('ignores keys pressed on something inside it', () => {
    const onPress = jest.fn()
    render(<div {...pressable(onPress)}>Open <a href="/user/root">root</a></div>)
    fireEvent.keyDown(screen.getByRole('link'), { key: 'Enter' })
    expect(onPress).not.toHaveBeenCalled()
  })

  it('gives nothing without something to do', () => {
    expect(pressable(null)).toEqual({})
  })
})
