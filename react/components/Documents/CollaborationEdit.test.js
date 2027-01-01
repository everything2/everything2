import React from 'react'
import { act, render, screen } from '@testing-library/react'
import CollaborationEdit from './CollaborationEdit'
import fixture from '../../__fixtures__/pagestate/collaborationEdit.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// captured from a seeded collaboration node (tools/seeds.pl) as an authenticated request.
const locked = { success: 1, doctext: 'Our text', public: 0 }
beforeEach(() => { global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => locked }) })
afterEach(() => { delete global.fetch })

describe('CollaborationEdit (collaborationEdit real pagestate fixture)', () => {
  it('mounts against the captured payload', async () => {
    await act(async () => { render(<CollaborationEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />) })
    expect(screen.getByRole('button', { name: /save changes/i })).toBeInTheDocument()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', async () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    await act(async () => { render(<CollaborationEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />) })
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})
