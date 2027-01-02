import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import EverythingUserPoll from './EverythingUserPoll'
import fixture from '../../__fixtures__/pagestate/everything_user_poll.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EverythingUserPoll (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EverythingUserPoll data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EverythingUserPoll data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('EverythingUserPoll loading and voting', () => {
  const reply = (body, status = 200) => ({ ok: status < 400, status, json: async () => body })
  const poll = {
    poll_id: 12,
    title: 'Best hat',
    question: 'Which hat?',
    poll_author: { node_id: 50, title: 'hatter' },
    poll_status: 'current',
    totalvotes: 3,
    options: ['Bowler', 'Fez'],
    results: ['1', '2'],
    user_vote: null
  }
  const listing = (polls) => reply({ success: 1, polls, has_more: false, total: polls.length, startat: 0, limit: 1 })
  const recorded = reply({
    success: 1,
    message: 'Vote recorded successfully',
    poll: { node_id: 12, title: 'Best hat', options: poll.options, poll_status: 'current', e2poll_results: ['2', '2'], totalvotes: 4, userVote: 0 }
  })

  // Answers, in the order the page asks
  const serve = (...answers) => {
    global.fetch = jest.fn(() => {
      const next = answers.shift()
      return next instanceof Error ? Promise.reject(next) : Promise.resolve(next)
    })
  }
  const show = async () => {
    render(<EverythingUserPoll data={fixture.contentData} user={{ guest: false }} />)
    await waitFor(() => expect(screen.queryByText('Loading current poll...')).toBeNull())
  }
  const voteFor = (name) => {
    fireEvent.click(screen.getByRole('radio', { name }))
    fireEvent.click(screen.getByRole('button', { name: 'vote' }))
  }

  afterEach(() => { delete global.fetch })

  it('loads the current poll', async () => {
    serve(listing([poll]))
    await show()
    expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/polls/list?status=current&limit=1'])
    expect(screen.getByRole('heading', { name: 'Which hat?' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'hatter' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Past polls' })).toHaveAttribute('href', '/title/Everything%20Poll%20Archive')
  })

  it.each([
    ['there is no current poll', listing([]), 'No current poll.'],
    ['the server refuses', reply({ success: 0, error: 'API requests must be made by the site itself' }), 'API requests must be made by the site itself'],
    ['the network fails', new Error('offline'), 'Network error: offline']
  ])('says so when %s', async (_, answer, text) => {
    serve(answer)
    await show()
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'vote' })).toBeNull()
  })

  it('shows results, not a form, once you have voted', async () => {
    serve(listing([{ ...poll, user_vote: 0 }]))
    await show()
    expect(screen.getByRole('row', { name: 'Bowler 1 33.33%' })).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'vote' })).toBeNull()
  })

  it('needs a choice before it will vote', async () => {
    serve(listing([poll]))
    await show()
    expect(screen.getByRole('button', { name: 'vote' })).toBeDisabled()
    fireEvent.click(screen.getByRole('button', { name: 'vote' }))
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })

  it('posts the vote and shows the new tally', async () => {
    serve(listing([poll]), recorded)
    await show()
    voteFor('Bowler')
    expect(await screen.findByRole('row', { name: 'Bowler 2 50.00%' })).toBeInTheDocument()
    expect(screen.getByRole('row', { name: 'Total 4 100.00%' })).toBeInTheDocument()
    const [url, opts] = global.fetch.mock.calls[1]
    expect(url).toBe('/api/poll/vote')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ poll_id: 12, choice: 0 })
  })

  it.each([
    ['a refusal', reply({ success: 0, error: 'You must be logged in to vote' }), 'You must be logged in to vote'],
    ['a poll that has closed', reply({ error: 'This poll is not open for voting', poll_status: 'closed' }, 400), 'This poll is not open for voting'],
    ['a network failure', new Error('offline'), 'Network error: offline']
  ])('shows %s, and voting again works', async (_, answer, text) => {
    serve(listing([poll]), answer, recorded)
    await show()
    voteFor('Bowler')
    expect(await screen.findByText(text)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'vote' }))
    expect(await screen.findByRole('row', { name: 'Bowler 2 50.00%' })).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
})
