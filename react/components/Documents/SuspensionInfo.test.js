import React from 'react'
import { render, screen } from '@testing-library/react'
import SuspensionInfo from './SuspensionInfo'
import fixture from '../../__fixtures__/pagestate/suspension_info.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('SuspensionInfo (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page gets the shared user object, which says `admin`, not `is_admin` (#4874)
describe('SuspensionInfo access', () => {
  const denied = /stumbled upon a page you can't access/
  it('lets admins in', () => {
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={{ node_id: 1, title: 'root', admin: true }} />)
    expect(screen.queryByText(denied)).toBeNull()
  })
  it('turns members away', () => {
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={{ node_id: 2, title: 'member' }} />)
    expect(screen.getByText(denied)).toBeInTheDocument()
  })
})
