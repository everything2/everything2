import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import WheelOfSurprise from './WheelOfSurprise'

describe('WheelOfSurprise spins', () => {
  const show = (gp, gpOptOut = false) => render(<WheelOfSurprise data={{ type: 'wheel_of_surprise' }} user={{ gp, gpOptOut }} />)
  const spinLeaves = (GP) => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, message: 'a shiny easter egg!', user: { GP } })
    })
    fireEvent.click(screen.getByRole('button', { name: 'Spin' }))
  }
  const realFetch = global.fetch
  afterEach(() => { global.fetch = realFetch })

  it('shows the prize when the spin leaves enough GP for another', async () => {
    show(20)
    spinLeaves(15)
    expect(await screen.findByText(/a shiny easter egg!/)).toBeInTheDocument()
    expect(await screen.findByRole('button', { name: 'Spin' })).toBeEnabled()
    expect(screen.queryByText(/don't have enough GP/)).not.toBeInTheDocument()
  })

  it('shows the prize, and no Spin button, when the spin leaves too little GP (#4862)', async () => {
    show(5)
    spinLeaves(0)
    expect(await screen.findByText(/you only have 0 GP/)).toBeInTheDocument()
    expect(screen.getByText(/a shiny easter egg!/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).not.toBeInTheDocument()
  })

  it('offers no Spin button to someone who arrives with too little GP', () => {
    show(4)
    expect(screen.getByText(/You need 5 GP, but you only have 4 GP/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).not.toBeInTheDocument()
  })

  it('turns away a member who opted out of GP', () => {
    show(20, true)
    expect(screen.getByText(/Your vow of poverty does not allow you to gamble/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).not.toBeInTheDocument()
  })
})
