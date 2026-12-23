import React from 'react'
import { render } from '@testing-library/react'
import GoOutside from './GoOutside'
import fixture from '../../__fixtures__/pagestate/go_outside.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('GoOutside (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<GoOutside data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<GoOutside data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page says what happened, the words live here (#4781)
describe('GoOutside outcomes', () => {
  it('steps outside', () => {
    const { container } = render(<GoOutside data={{ type: 'go_outside', success: 1 }} />)
    expect(container.querySelector('.go-outside__success-box').textContent).toBe('You step outside. You see many noders here.')
  })
  it('is locked in', () => {
    const { container } = render(<GoOutside data={{ type: 'go_outside', success: 0, locked_in: 1, remaining_time: 7 }} />)
    expect(container.querySelector('.go-outside__success-box')).toBeNull()
    expect(container.textContent).toContain('You cannot change rooms for 7 minutes.')
    expect(container.textContent).toContain('You can still send private messages, however, or talk to people in your current room.')
  })
})
