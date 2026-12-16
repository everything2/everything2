import React from 'react'
import { render } from '@testing-library/react'
import MyAchievements from './MyAchievements'
import fixture from '../../__fixtures__/pagestate/my_achievements.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('MyAchievements (real pagestate fixture)', () => {
  // The page checks for new achievements when it opens; answer that with a refusal so the captured
  // list stays as rendered.
  beforeEach(() => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0 }) })
  })
  afterEach(() => {
    delete global.fetch
  })
  it('mounts against the captured payload', () => {
    const { container } = render(<MyAchievements data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<MyAchievements data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('MyAchievements checks for new achievements when it opens', () => {
  const { screen, waitFor } = require('@testing-library/react')
  const base = {
    type: 'my_achievements',
    achieved: [{ id: 1, display: '<strong>Old Friend</strong>', type: 'writeup', subtype: null }],
    unachieved: [{ id: 2, display: '<strong>Iron Noder</strong>', type: 'writeup', subtype: null }],
    achieved_count: 1,
    total_count: 2
  }
  afterEach(() => {
    delete global.fetch
  })

  it('posts to the check API and shows what it awarded', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({
        success: 1,
        awarded: [2],
        achieved: [...base.achieved, base.unachieved[0]],
        unachieved: [],
        achieved_count: 2,
        total_count: 2
      })
    })
    render(<MyAchievements data={base} />)
    expect(screen.getByText(/You have reached/).textContent).toMatch(/1 out of a total of 2/)

    await waitFor(() => expect(screen.getByText('You just earned a new achievement!')).toBeTruthy())
    expect(global.fetch).toHaveBeenCalledWith('/api/achievements/check', expect.objectContaining({ method: 'POST' }))
    expect(screen.getByText(/You have reached/).textContent).toMatch(/2 out of a total of 2/)
    expect(screen.getByText("You've earned all available achievements!")).toBeTruthy()
  })

  it('keeps the list it arrived with when nothing is new', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1, awarded: [], ...base }) })
    render(<MyAchievements data={base} />)
    await waitFor(() => expect(global.fetch).toHaveBeenCalled())
    expect(screen.queryByText(/You just earned/)).toBeNull()
    expect(screen.getByText('Iron Noder')).toBeTruthy()
  })

  it('keeps the list if the check fails', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0, error: 'nope' }) })
    render(<MyAchievements data={base} />)
    await waitFor(() => expect(global.fetch).toHaveBeenCalled())
    expect(screen.getByText('Old Friend')).toBeTruthy()
    expect(screen.queryByText(/You just earned/)).toBeNull()
  })
})

describe('MyAchievements displays', () => {
  const { screen } = require('@testing-library/react')
  it('turns bracket links in a display into links', () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 0 }) })
    render(
      <MyAchievements
        data={{
          type: 'my_achievements',
          achieved: [{ id: 7, display: '<strong>[THE IRON NODER CHALLENGE|IRON NODER]</strong><br /><i>30 writeups</i>' }],
          unachieved: [],
          achieved_count: 1,
          total_count: 1
        }}
      />
    )
    const link = screen.getByText('IRON NODER')
    expect(link.closest('a')).toBeTruthy()
    expect(screen.queryByText(/\[THE IRON NODER/)).toBeNull()
    delete global.fetch
  })
})
