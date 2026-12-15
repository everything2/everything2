import React from 'react'
import { render } from '@testing-library/react'
import VotingExperienceSystem from './VotingExperienceSystem'
import fixture from '../../__fixtures__/pagestate/voting_experience_system.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('VotingExperienceSystem (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<VotingExperienceSystem data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<VotingExperienceSystem data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('VotingExperienceSystem voting GP line (#4882)', () => {
  const base = { levels: [], first_level: 0, second_level: 12, user_level: 1 }
  const { getByText, queryByText } = require('@testing-library/react').screen

  it('shows the chance from vote settings, not a fixed 1 in 3', () => {
    render(<VotingExperienceSystem data={{ ...base, vote_gp_chance: 0.4 }} />)
    expect(getByText(/40% chance of earning you 1 GP/)).toBeInTheDocument()
    expect(queryByText(/1 in 3/)).toBeNull()
  })

  it('says changed votes and opted-out members get no GP', () => {
    render(<VotingExperienceSystem data={{ ...base, vote_gp_chance: 0.4 }} />)
    expect(getByText(/Changing a vote you have already cast earns nothing/)).toBeInTheDocument()
    expect(getByText(/opted out of GP never receive it/)).toBeInTheDocument()
  })

  it('handles a chance of zero, missing, or certain', () => {
    const { voteGpText } = require('./VotingExperienceSystem')
    expect(voteGpText(0)).toMatch(/does not currently earn GP/)
    expect(voteGpText(undefined)).toMatch(/does not currently earn GP/)
    expect(voteGpText('0.25')).toMatch(/25% chance/)
    expect(voteGpText(1)).toMatch(/Each new vote you cast earns you 1 GP/)
  })
})
