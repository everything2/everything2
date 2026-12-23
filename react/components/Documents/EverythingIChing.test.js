import React from 'react'
import { render } from '@testing-library/react'
import EverythingIChing from './EverythingIChing'
import fixture from '../../__fixtures__/pagestate/everything_i_ching.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EverythingIChing (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EverythingIChing data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EverythingIChing data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page sends a state, the words live here (#4781)
describe('EverythingIChing states', () => {
  it.each([
    ['no_writeups', 'The I-Ching hexagram writeups are not available in this database. This page requires the 64 hexagram writeup nodes to function.'],
  ])('%s', (state, text) => {
    const { container } = render(<EverythingIChing data={{ state }} user={{}} />)
    expect(container.textContent).toBe(text)
  })
})
