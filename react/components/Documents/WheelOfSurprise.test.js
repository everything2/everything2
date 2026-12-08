import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import WheelOfSurprise from './WheelOfSurprise'
import fixture from '../../__fixtures__/pagestate/wheel_of_surprise.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('WheelOfSurprise (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<WheelOfSurprise data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<WheelOfSurprise data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('WheelOfSurprise spins', () => {
  const show = (userGP) =>
    render(<WheelOfSurprise data={{ userGP, hasGPOptout: 0, isHalloween: 0 }} user={{ guest: false }} />)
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
})
