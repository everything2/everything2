import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import { RepThresholdSetting } from './Settings'

// repThreshold: '' = site default (key removed), 'none' = never hide, else a number
describe('RepThresholdSetting', () => {
  const setup = (value) => {
    const onChange = jest.fn()
    render(<RepThresholdSetting value={value} siteDefault={-8} onChange={onChange} />)
    return { onChange, select: screen.getByLabelText('Low-reputation writeups:') }
  }

  it('shows the site default when nothing is set', () => {
    const { select } = setup('')
    expect(select.value).toBe('default')
    expect(screen.getByRole('option', { name: /reputation -8 or below \(site default\)/ })).toBeInTheDocument()
    expect(screen.queryByRole('spinbutton')).not.toBeInTheDocument()
  })

  it("reads 'none' as never hide", () => {
    expect(setup('none').select.value).toBe('none')
  })

  it('shows a stored number in the box', () => {
    const { select } = setup('-12')
    expect(select.value).toBe('custom')
    expect(screen.getByRole('spinbutton').value).toBe('-12')
  })

  it('saves what each choice means', () => {
    const { select, onChange } = setup('-12')
    fireEvent.change(select, { target: { value: 'none' } })
    fireEvent.change(select, { target: { value: 'default' } })
    fireEvent.change(select, { target: { value: 'custom' } })
    expect(onChange.mock.calls.map(c => c[0])).toEqual(['none', '', '-8'])
  })

  it('saves a typed number and ignores junk', () => {
    const { onChange } = setup('-8')
    const box = screen.getByRole('spinbutton')
    fireEvent.change(box, { target: { value: '-20' } })
    fireEvent.change(box, { target: { value: '0' } })
    fireEvent.change(box, { target: { value: '99999' } })
    expect(onChange.mock.calls.map(c => c[0])).toEqual(['-20', '0'])
  })
})
