import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import BuffaloGenerator from './BuffaloGenerator'

afterEach(() => { delete global.fetch; openAt() })

const page = (type) => render(<BuffaloGenerator data={{ type }} />)
const words = (container) => container.textContent

describe('BuffaloGenerator', () => {
  it.each(['buffalo_generator', 'buffalo_haiku_generator'])('%s uses every word by default', (type) => {
    // Math.random() near 1 picks the last word, "pants", which only-buffalo mode never has
    const random = jest.spyOn(Math, 'random').mockReturnValue(0.05).mockReturnValueOnce(0.99)
    const { container } = page(type)
    expect(words(container)).toMatch(/pants/i)
    random.mockRestore()
  })

  it.each(['buffalo_generator', 'buffalo_haiku_generator'])('%s?onlybuffalo=1 has only buffalo', (type) => {
    openAt('?onlybuffalo=1')
    const random = jest.spyOn(Math, 'random').mockReturnValue(0.05).mockReturnValueOnce(0.99)
    const { container } = page(type)
    expect(words(container)).toMatch(/buffalo/i)
    expect(words(container)).not.toMatch(/pants/i)
    random.mockRestore()
  })
})
