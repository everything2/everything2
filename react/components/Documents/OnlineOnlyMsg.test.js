import React from 'react'
import { render } from '@testing-library/react'
import OnlineOnlyMsg from './OnlineOnlyMsg'
import fixture from '../../__fixtures__/pagestate/online_only_msg.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('OnlineOnlyMsg (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<OnlineOnlyMsg data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<OnlineOnlyMsg data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page read a setting it never received, so it always said "disabled" (#4873)
describe('OnlineOnlyMsg option status', () => {
  const { screen, waitFor } = require('@testing-library/react')
  afterEach(() => { delete global.fetch })
  const member = { node_id: 5, title: 'member' }

  it.each([
    [1, /currently have this option enabled/],
    [0, /currently have this option disabled/],
  ])('reads getofflinemsgs=%s from the preferences API', async (value, text) => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ getofflinemsgs: value }) })
    render(<OnlineOnlyMsg data={{}} user={member} />)
    await waitFor(() => expect(screen.getByText(text)).toBeInTheDocument())
    expect(global.fetch).toHaveBeenCalledWith('/api/preferences/get', expect.any(Object))
  })

  it('links to Settings, not "user settings"', () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({}) })
    render(<OnlineOnlyMsg data={{}} user={member} />)
    expect(screen.getByRole('link', { name: 'Settings' }).getAttribute('href')).toBe('/title/Settings#advanced')
    expect(screen.queryByText('user settings')).toBeNull()
  })

  it('does not ask for a guest', () => {
    global.fetch = jest.fn()
    render(<OnlineOnlyMsg data={{}} user={{ node_id: 779713, title: 'Guest User', guest: true }} />)
    expect(global.fetch).not.toHaveBeenCalled()
    expect(screen.queryByText(/currently have this option/)).toBeNull()
  })
})
