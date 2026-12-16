import React from 'react'
import { render } from '@testing-library/react'
import VotingOracle from './VotingOracle'
import fixture from '../../__fixtures__/pagestate/voting_oracle.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('VotingOracle (real pagestate fixture)', () => {
  // The fixture was captured as Guest User, and guests are now sent to the login page (#4895), so
  // its guest contentData never reaches this component. Mount the captured chrome with a member's
  // contentData instead.
  const memberData = {
    type: 'voting_oracle',
    vote_count: 1200,
    upvote_count: 900,
    downvote_count: 300,
    total_votes: 500000,
    votable_writeups: 40000,
    percent_of_all_votes: '0.24',
    percent_upvotes: '75.00',
    percent_writeups_voted: '3.00'
  }
  it('mounts against the captured payload', () => {
    const { container } = render(<VotingOracle data={memberData} e2={fixture} user={fixture.user || {}} />)
    expect(container.textContent).toContain('1,200')
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<VotingOracle data={memberData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})
