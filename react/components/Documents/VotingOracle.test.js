import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import VotingOracle from './VotingOracle'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/voting_oracle': answer }); return render(<VotingOracle />) }

describe('VotingOracle', () => {
  it('sums up your votes', async () => {
    const { container } = show({ success: 1, vote_count: 1200, upvote_count: 900, downvote_count: 300,
      percent_of_all_votes: '0.1200', percent_upvotes: '75.000', percent_writeups_voted: '1.500' })
    await screen.findByText('Total Votes Cast')
    expect(container.querySelector('.voting-oracle__oracle').textContent).toBe(
      'Thou hast cast 1,200 votes... 0.1200% of the judgements made of all time, across 1.500% of all votable writeups. Of these, 75.000% are upvotes.')
    expect([...container.querySelectorAll('.voting-oracle__stat-value')].map((n) => n.textContent)).toEqual(['1,200', '900', '300'])
  })

  it.each([
    [1, '...thou art too young yet. Come back soon.'],
    [0, 'Thou hast grown, but are still yet a man. Prove thy judgment!'],
  ])('has words for someone who has not voted (level zero: %i)', async (is_level_zero, text) => {
    show({ success: 1, no_votes: 1, is_level_zero })
    expect(await screen.findByText(text)).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
