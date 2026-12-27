import React from 'react'
import { screen, fireEvent, showPage } from '../../test-utils'
import Alphabetizer from './Alphabetizer'

const PLAIN = { success: 1, separator: '0', sort_order: 0, ignore_case: 1, format_links: 0 }
const open = (saved) => showPage(<Alphabetizer />, '/api/alphabetizer', { ...PLAIN, ...saved })
const sort = (text) => {
  fireEvent.change(screen.getByRole('textbox'), { target: { value: text } })
  fireEvent.click(screen.getByRole('button', { name: 'Alphabetize' }))
  return document.querySelector('.alphabetizer__output').textContent
}

afterEach(() => { delete global.fetch })

describe('Alphabetizer', () => {
  it('opens with the options they saved', async () => {
    await open({ separator: '2', sort_order: 1, ignore_case: 0, format_links: 1 })
    expect(screen.getByRole('combobox')).toHaveValue('2')
    expect(screen.getByLabelText('reverse')).toBeChecked()
    expect(screen.getByLabelText(/ignore case/)).not.toBeChecked()
    expect(screen.getByLabelText('make everything an E2 link')).toBeChecked()
    expect(sort('pear\napple')).toBe('<li>[pear]</li>\n<li>[apple]</li>')
  })

  it('sorts past the articles, whatever the case', async () => {
    await open()
    expect(sort('the Zebra\n\nbanana\nAn Apple\nCherry')).toBe('An Apple\nbanana\nCherry\nthe Zebra')
  })

  it('puts a line break after each when asked', async () => {
    await open()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '1' } })
    expect(sort('b\na')).toBe('a<br>\nb<br>')
  })

  it('has nothing to show for nothing', async () => {
    await open()
    fireEvent.click(screen.getByRole('button', { name: 'Alphabetize' }))
    expect(document.querySelector('.alphabetizer__output')).toBeNull()
  })
})
