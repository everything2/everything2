import React from 'react'
import { render, fireEvent } from '@testing-library/react'
import CacheDump from './CacheDump'
import fixture from '../../__fixtures__/pagestate/cache_dump.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('CacheDump (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<CacheDump data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<CacheDump data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page sends a state, the words live here (#4781)
describe('CacheDump states', () => {
  it.each([
    ['admin_only', 'This page is restricted to administrators.'],
  ])('%s', (state, text) => {
    const { container } = render(<CacheDump data={{ state }} user={{}} />)
    expect(container.textContent).toBe(text)
  })
})

describe('CacheDump group members', () => {
  it('names a member that has been deleted', () => {
    const group = { group_id: 1, group_title: 'crew', group_type: 'usergroup', member_count: 2, members: [{ node_id: 5, title: 'someone', type: 'user' }, { node_id: 6, deleted: 1 }] }
    const { container } = render(<CacheDump data={{ group_cache: [group], group_cache_size: 1 }} />)
    fireEvent.click(container.querySelector('.cache-dump__expand-link'))
    const members = [...container.querySelectorAll('.cache-dump__member-list li')].map((li) => li.textContent)
    expect(members).toEqual(['someone (user)', '(deleted node 6) (unknown)'])
  })
})
