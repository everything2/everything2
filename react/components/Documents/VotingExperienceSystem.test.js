import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import VotingExperienceSystem from './VotingExperienceSystem'
import { voteGpText } from './VotingExperienceSystem'

afterEach(() => { delete global.fetch; openAt() })

const level = (n) => ({ level: n, title: `Title ${n}`, xp: '100', writeups: '5', votes: '50', cools: 'NONE', is_user_level: 0 })
const answer = (url) => {
  const asked = new URLSearchParams(url.split('?')[1])
  const [first, second] = [Number(asked.get('first_level')), Number(asked.get('second_level'))]
  return { success: 1, first_level: first, second_level: second, vote_gp_chance: 0.4,
    levels: Array.from({ length: second - first + 1 }, (_, i) => level(first + i)) }
}
const asked = (fetch, call = 0) => fetch.mock.calls[call][0]

describe('VotingExperienceSystem', () => {
  it('shows levels 0 to 12, and the voting GP chance from vote settings (#4882)', async () => {
    const fetch = mockApi({ '/api/levels/get_levels': answer })
    render(<VotingExperienceSystem />)
    expect(await screen.findByText('Title 12')).toBeInTheDocument()
    expect(asked(fetch)).toBe('/api/levels/get_levels?first_level=0&second_level=12')
    expect(screen.getByText(/40% chance of earning you 1 GP/)).toBeInTheDocument()
    expect(screen.getByText(/Changing a vote you have already cast earns nothing/)).toBeInTheDocument()
    expect(screen.queryByText(/1 in 3/)).toBeNull()
  })

  it.each([
    ['?fstlevel=3&sndlevel=8', 3, 8],
    ['?sndlevel=20', 0, 20],
    ['?fstlevel=7&sndlevel=3', 0, 12],      // backwards
    ['?fstlevel=1e20&sndlevel=1e20', 0, 12], // not a level
    ['?fstlevel=20', 0, 12],                 // past the default second level
    ['?fstlevel=10&sndlevel=500', 10, 109]   // 100 levels at most
  ])('opens at the levels in %s', async (search, first, second) => {
    openAt(search)
    const fetch = mockApi({ '/api/levels/get_levels': answer })
    render(<VotingExperienceSystem />)
    await screen.findByText(`Title ${first}`)
    expect(asked(fetch)).toBe(`/api/levels/get_levels?first_level=${first}&second_level=${second}`)
    expect(screen.getByDisplayValue(String(second))).toBeInTheDocument()
  })

  it('shows other levels when asked, and refuses a backwards range itself', async () => {
    const fetch = mockApi({ '/api/levels/get_levels': answer })
    const { container } = render(<VotingExperienceSystem />)
    await screen.findByText('Title 12')
    const [first, second] = container.querySelectorAll('form input[type="number"], form input[type="text"]')
    fireEvent.change(first, { target: { value: '20' } })
    fireEvent.submit(container.querySelector('form'))
    expect(await screen.findByText(/must be greater than or equal/)).toBeInTheDocument()
    expect(fetch).toHaveBeenCalledTimes(1)

    fireEvent.change(second, { target: { value: '22' } })
    fireEvent.submit(container.querySelector('form'))
    expect(await screen.findByText('Title 22')).toBeInTheDocument()
    expect(asked(fetch, 1)).toBe('/api/levels/get_levels?first_level=20&second_level=22')
    expect(screen.queryByText('Title 12')).toBeNull()
  })

  it('shows the API error', async () => {
    mockApi({ '/api/levels/get_levels': { success: 0, error: 'Levels are out' } })
    render(<VotingExperienceSystem />)
    expect(await screen.findByText(/Levels are out/)).toBeInTheDocument()
  })
})

describe('voteGpText', () => {
  it('handles a chance of zero, missing, or certain', () => {
    expect(voteGpText(0)).toMatch(/does not currently earn GP/)
    expect(voteGpText(undefined)).toMatch(/does not currently earn GP/)
    expect(voteGpText('0.25')).toMatch(/25% chance/)
    expect(voteGpText(1)).toMatch(/Each new vote you cast earns you 1 GP/)
    expect(voteGpText(0.4)).toMatch(/opted out of GP never receive it/)
  })
})
