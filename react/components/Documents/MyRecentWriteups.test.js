import React from 'react'
import { render } from '@testing-library/react'
import MyRecentWriteups from './MyRecentWriteups'
import fixture from '../../__fixtures__/pagestate/my_recent_writeups.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('MyRecentWriteups (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<MyRecentWriteups data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<MyRecentWriteups data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
  it('sources the viewer identity link from the user prop, not contentData (#4399)', () => {
    const data = { type: 'my_recent_writeups', writeup_count: 3 }
    const { container } = render(<MyRecentWriteups data={data} user={{ node_id: 12345, title: 'Viewer' }} />)
    expect(container.textContent).toContain('you have published')
    expect(container.querySelector('a.my-recent-writeups__link').getAttribute('href')).toBe('/?node_id=12345')
  })
  it('says which day a year ago was (#4781)', () => {
    jest.useFakeTimers({ now: new Date('2026-12-22T23:30:00Z') })
    const { container } = render(<MyRecentWriteups data={{ writeup_count: 1 }} user={{ node_id: 2 }} />)
    jest.useRealTimers()
    expect(container.textContent).toBe('Since one year ago, on Monday, December 22, 2025, you have published 1 writeup.')
  })
})
