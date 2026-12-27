import React from 'react'
import { fireEvent, screen, waitFor, mockApi, render, showPage } from '../../test-utils'
import BlindVotingBooth from './BlindVotingBooth'

const BOOTH = '/api/blind_voting_booth'
const writeup = (id, title) => ({
  success: 1, writeup: { node_id: id, title, doctext: `the text of ${title}` }, parent: { node_id: id + 1, title: 'a node' }, votesLeft: 5,
})
const vote = (name = 'Upvote this writeup') => {
  fireEvent.click(screen.getByTitle(name))
  fireEvent.click(screen.getByText('Cast Vote'))
}

beforeEach(() => { window.scrollTo = jest.fn() })
afterEach(() => { delete global.fetch })

// The booth is blind: who wrote it and how it's doing come back with the vote, not before (#4266)
describe('BlindVotingBooth', () => {
  it('says who wrote it, and its reputation, only after the vote', async () => {
    const post = jest.fn(async () => ({ json: async () => ({ success: true, votes_remaining: 4, reputation: 3, author: { node_id: 12345, title: 'revealeduser' } }) }))
    await showPage(<BlindVotingBooth />, BOOTH, writeup(999, 'A Test Writeup'), post)
    expect(screen.getByText('the text of A Test Writeup')).toBeInTheDocument()
    expect(screen.getByText('5 votes remaining today')).toBeInTheDocument()
    expect(screen.getByText('by ???')).toBeInTheDocument()

    vote()
    expect(await screen.findByRole('link', { name: 'revealeduser' })).toHaveAttribute('href', '/user/revealeduser')
    expect(screen.queryByText('by ???')).toBeNull()
    expect(screen.getByText('+3')).toBeInTheDocument()
    expect(post.mock.calls.map(([url, { body }]) => [url, JSON.parse(body)])).toEqual([['/api/vote/writeup/999', { weight: 1 }]])
  })

  it('tells the sidebar how many votes are left (#4873)', async () => {
    const seen = []
    const listener = (e) => seen.push(e.detail)
    window.addEventListener('e2:userUpdate', listener)
    await showPage(<BlindVotingBooth />, BOOTH, writeup(999, 'A'), async () => ({ json: async () => ({ success: true, votes_remaining: 4, reputation: 1 }) }))
    vote('Downvote this writeup')
    await waitFor(() => expect(seen).toEqual([{ votesleft: 4 }]))
    window.removeEventListener('e2:userUpdate', listener)
  })

  it("says why a vote didn't count, and leaves it blind", async () => {
    await showPage(<BlindVotingBooth />, BOOTH, writeup(999, 'A'), async () => ({ json: async () => ({ success: false, error: 'Already voted' }) }))
    vote()
    expect(await screen.findByText('Already voted')).toBeInTheDocument()
    expect(screen.getByText('by ???')).toBeInTheDocument()
  })

  it.each([
    ['skipped', async () => fireEvent.click(screen.getByText('Skip this writeup'))],
    ['voted on', async () => { vote(); fireEvent.click(await screen.findByText('Another writeup, please')) }],
  ])('brings another once this one is %s, blind again', async (_, next) => {
    const waiting = [writeup(1, 'First'), writeup(3, 'Second')]
    mockApi({ [BOOTH]: () => waiting.shift(), '/api/vote/writeup/1': { success: true, votes_remaining: 4, reputation: 9, author: { title: 'someone' } } })
    render(<BlindVotingBooth />)
    await screen.findByText('First')

    await next()
    expect(await screen.findByText('Second')).toBeInTheDocument()
    expect(screen.queryByText('First')).toBeNull()
    expect(screen.getByText('by ???')).toBeInTheDocument()
    expect(screen.getByText('Cast Vote')).toBeDisabled()
    expect(window.scrollTo).toHaveBeenCalledWith(0, 0)
  })

  it.each([
    ['no_votes_left', "You're done for today - no votes remaining."],
    ['no_writeups', 'Could not find a writeup to vote on. Try again later.'],
  ])('%s', async (state, text) => {
    const { container } = await showPage(<BlindVotingBooth />, BOOTH, { success: 1, state })
    expect(container.querySelector('.voting-booth__notice').textContent).toBe(text)
    expect(container.querySelector('.voting-booth__card')).toBeNull()
  })

  it('looks again when asked to', async () => {
    const waiting = [{ success: 1, state: 'no_writeups' }, writeup(1, 'Found one')]
    mockApi({ [BOOTH]: () => waiting.shift() })
    render(<BlindVotingBooth />)
    fireEvent.click(await screen.findByText('Try again'))
    expect(await screen.findByText('Found one')).toBeInTheDocument()
  })
})
