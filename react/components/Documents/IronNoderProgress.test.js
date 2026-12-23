import React from 'react'
import { render } from '@testing-library/react'
import IronNoderProgress from './IronNoderProgress'
import fixture from '../../__fixtures__/pagestate/iron_noder_progress.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('IronNoderProgress (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<IronNoderProgress data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<IronNoderProgress data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// This year's page sends a state (#4781); the past-years page still sends its own words
describe('IronNoderProgress without a list', () => {
  const box = (data) => render(<IronNoderProgress data={data} />).container.querySelector('.iron-noder__error').textContent
  it('explains this year', () => {
    expect(box({ year: 2026, is_historical: 0, state: 'no_group' })).toBe('Unable to find a list of iron noders.')
  })
  it('shows what the past-years page says', () => {
    expect(box({ year: 2012, is_historical: 1, error: 'No list for 2012.' })).toBe('No list for 2012.')
  })
})
