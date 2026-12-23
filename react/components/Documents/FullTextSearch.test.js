import React from 'react'
import { render } from '@testing-library/react'
import FullTextSearch from './FullTextSearch'
import fixture from '../../__fixtures__/pagestate/full_text_search.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('FullTextSearch (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<FullTextSearch data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<FullTextSearch data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('FullTextSearch form', () => {
  it('searches our engine from this page (#4781)', () => {
    const { container } = render(<FullTextSearch data={{ type: 'full_text_search' }} e2={{ node_id: 42 }} />)
    const value = (name) => container.querySelector(`input[name="${name}"]`).value
    expect(value('cx')).toBe('017923811620760923756:pspyfx78im4')
    expect(value('node_id')).toBe('42')
  })
})
