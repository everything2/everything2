import React from 'react'
import { render } from '@testing-library/react'
import GpOptouts from './GpOptouts'
import fixture from '../../__fixtures__/pagestate/gp_optouts.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('GpOptouts (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<GpOptouts data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<GpOptouts data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page sends a state, the words live here (#4781)
describe('GpOptouts states', () => {
  it.each([
    ['prepare_failed', 'Database query failed'],
    ['execute_failed', 'Query execution failed'],
  ])('%s', (state, text) => {
    const { container } = render(<GpOptouts data={{ state }} user={{}} />)
    expect(container.textContent).toBe(text)
  })
})
