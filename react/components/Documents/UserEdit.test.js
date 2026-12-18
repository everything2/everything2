import React from 'react'
import { render } from '@testing-library/react'
import UserEdit from './UserEdit'
import fixture from '../../__fixtures__/pagestate/user_edit.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// captured as an authenticated (root) request -- this is an auth-gated view.
describe('UserEdit (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<UserEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<UserEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// user.email used to hold 40 characters and prod cut longer addresses off (#4914)
describe('UserEdit field limits', () => {
  it('takes an email address up to 254 characters and a real name up to 40', () => {
    const { container } = render(<UserEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container.querySelector('input[name="email"]').getAttribute('maxlength')).toBe('254')
    expect(container.querySelector('input[name="realname"]').getAttribute('maxlength')).toBe('40')
  })
})
