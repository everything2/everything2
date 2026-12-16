import React from 'react'
import { render } from '@testing-library/react'
import Decloaker from './Decloaker'
import fixture from '../../__fixtures__/pagestate/decloaker.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('Decloaker (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Decloaker data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Decloaker data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// #4873: no stray "0" for guests; recloak only for members who can cloak
describe('Decloaker', () => {
  const { waitFor, screen } = require('@testing-library/react')
  afterEach(() => { delete global.fetch })

  it('shows guests the message and nothing else (no stray 0)', () => {
    const { container } = render(<Decloaker data={{ success: 0, message: 'The Treaty of Algeron prohibits your presence.' }} />)
    const paras = [...container.querySelectorAll('p')].map((p) => p.textContent)
    expect(paras).toHaveLength(2)
    expect(container.textContent).not.toMatch(/0$/)
  })

  it.each([
    [1, 'offers', 1],
    [0, 'does not offer', 0],
  ])('when can_cloak is %s it %s "Back into the shadows"', async (canCloak, _, buttons) => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1 }) })
    render(<Decloaker data={{ success: 1, can_cloak: canCloak, message: 'Uncloaking...' }} />)
    await waitFor(() => expect(screen.getByText('...like a new-born babe....')).toBeInTheDocument())
    expect(screen.queryAllByRole('button', { name: 'Back into the shadows' })).toHaveLength(buttons)
  })
})
