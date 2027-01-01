import React from 'react'
import { render } from '@testing-library/react'
import Debatecomment from './Debatecomment'
import fixture from '../../__fixtures__/pagestate/debatecomment.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// captured from a seeded debate node (tools/seeds.pl) as an authenticated request.
beforeEach(() => { global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1 }) }) })
afterEach(() => { delete global.fetch })

describe('Debatecomment (debatecomment real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Debatecomment data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Debatecomment data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('Debatecomment, opened', () => {
  const data = fixture.contentData
  const open = (more, user = { guest: false }) => render(<Debatecomment data={{ ...data, ...more }} user={user} />)

  it('marks a discussion as read from its first page', () => {
    open({ is_root: 1 })
    expect(global.fetch.mock.calls).toEqual([[`/api/debatecomments/${data.debatecomment.node_id}/action/read`, { method: 'POST', credentials: 'same-origin' }]])
  })

  it.each([
    ["a reply's page", { is_root: 0 }, { guest: false }],
    ['a guest', { is_root: 1 }, { guest: true }],
    ['someone turned away', { permission_denied: 1, debatecomment: undefined }, { guest: false }],
  ])('not for %s', (_, more, user) => {
    open(more, user)
    expect(global.fetch).not.toHaveBeenCalled()
  })
})
