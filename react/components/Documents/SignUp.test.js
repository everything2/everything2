import React from 'react'
import { render } from '@testing-library/react'
import SignUp from './SignUp'
import fixture from '../../__fixtures__/pagestate/sign_up.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('SignUp (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SignUp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SignUp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Signed-in members got the whole Sign Up form (#4875)
describe('SignUp when already signed in', () => {
  it('says so instead of showing the form', () => {
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={{ node_id: 5, title: 'member', guest: false }} />)
    expect(container.querySelector('form')).toBeNull()
    expect(container.textContent).toContain("You're already signed in as member.")
  })
  it('shows guests the form', () => {
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={{ node_id: 779713, title: 'Guest User', guest: true }} />)
    expect(container.querySelector('form')).not.toBeNull()
  })
})
