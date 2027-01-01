import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import EditorHideWriteup from './EditorHideWriteup'

describe('EditorHideWriteup', () => {
  it.each([
    ['Hide from New Writeups', false],
    ['Show in New Writeups', true]
  ])('says "%s", and asks about the entry when it is pressed', (label, notnew) => {
    const onPress = jest.fn()
    const entry = { node_id: 12345, notnew }
    render(<EditorHideWriteup entry={entry} onPress={onPress} />)
    const eye = screen.getByRole('button', { name: label })
    expect(eye).toHaveAttribute('title', label)
    expect(eye.textContent).toBe('()')

    fireEvent.click(eye)
    fireEvent.keyDown(eye, { key: 'Enter' })
    expect(onPress.mock.calls).toEqual([[entry], [entry]])
  })
})
