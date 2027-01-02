import React from 'react'
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react'
import EverythingPollDirectory from './EverythingPollDirectory'
import { answerDialog } from '../../test-utils'
import fixture from '../../__fixtures__/pagestate/everything_poll_directory.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EverythingPollDirectory (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EverythingPollDirectory data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EverythingPollDirectory data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// #4390: viewer admin status reads from the global `user` prop, NOT from page
// contentData (which used to re-emit is_admin -- the same bytes shipped twice).
describe('EverythingPollDirectory — admin gating from the user prop (#4390)', () => {
  it('shows the admin-only "Show old polls" toggle when user.admin is true', () => {
    const { container } = render(<EverythingPollDirectory user={{ admin: true }} />)
    expect(container.textContent).toMatch(/show old polls/i)
  })

  it('hides the admin-only toggle when user.admin is false', () => {
    const { container } = render(<EverythingPollDirectory user={{ admin: false }} />)
    expect(container.textContent).not.toMatch(/show old polls/i)
  })

  it('treats a missing user prop as non-admin (no admin toggle, no crash)', () => {
    const { container } = render(<EverythingPollDirectory user={undefined} />)
    expect(container.textContent).not.toMatch(/show old polls/i)
  })
})

describe('EverythingPollDirectory requests', () => {
  const reply = (body, status = 200) => ({ ok: status < 400, status, json: async () => body })
  const poll = (o = {}) => ({
    poll_id: 11,
    title: 'Best soup',
    question: 'Which soup is best?',
    poll_author: { node_id: 50, title: 'souper' },
    poll_status: 'new',
    totalvotes: 0,
    options: ['Leek', 'Tomato'],
    results: [],
    user_vote: null,
    ...o
  })
  const open = poll({ poll_id: 12, title: 'Best hat', question: 'Which hat?', poll_status: 'current', options: ['Bowler', 'Fez'], totalvotes: 3, results: ['1', '2'] })
  const listing = (polls, o = {}) => reply({ success: 1, polls, has_more: false, total: polls.length, startat: 0, limit: 8, ...o })
  const admin = { admin: true, node_id: 7 }

  // list: what GET /api/polls/list answers (or a function of the url); post: answers to each POST in turn
  const serve = (list, ...post) => {
    global.fetch = jest.fn((url, opts) => {
      const next = opts?.method === 'POST' ? post.shift() : typeof list === 'function' ? list(url) : list
      return next instanceof Error ? Promise.reject(next) : Promise.resolve(next)
    })
  }
  const posts = () => global.fetch.mock.calls.filter(([, o]) => o?.method === 'POST')
  const lists = () => global.fetch.mock.calls.filter(([, o]) => o.method === 'GET').map(([url]) => url)
  const show = async (user = admin) => {
    render(<EverythingPollDirectory user={user} />)
    await waitFor(() => expect(screen.queryByText('Loading polls...')).toBeNull())
  }

  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  describe('listing', () => {
    it('asks for the open polls and shows them', async () => {
      serve(listing([open, poll()]))
      await show({ admin: false })
      expect(lists()).toEqual(['/api/polls/list?status=active&startat=0&limit=8'])
      expect(screen.getByRole('link', { name: 'Best hat' })).toHaveAttribute('href', '/node/12')
      expect(screen.getByRole('heading', { name: 'Best soup (new)' })).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'make current' })).toBeNull()
      expect(screen.queryByRole('button', { name: 'delete' })).toBeNull()
      expect(screen.queryByRole('link', { name: 'edit' })).toBeNull()
    })

    it('pages forward and back', async () => {
      serve((url) => listing([open], { has_more: url.includes('startat=0') }))
      await show()
      expect(screen.queryByRole('link', { name: 'previous' })).toBeNull()
      fireEvent.click(screen.getByRole('link', { name: 'next' }))
      fireEvent.click(await screen.findByRole('link', { name: 'previous' }))
      await screen.findByRole('link', { name: 'next' })
      expect(lists()).toEqual([0, 8, 0].map((n) => `/api/polls/list?status=active&startat=${n}&limit=8`))
    })

    it('switches to the old polls, from their first page', async () => {
      serve((url) => listing([open], { has_more: url.includes('startat=0') }))
      await show()
      fireEvent.click(screen.getByRole('link', { name: 'next' }))
      await screen.findByRole('link', { name: 'previous' })
      fireEvent.click(screen.getByRole('button', { name: 'Show old polls' }))
      await waitFor(() => expect(lists().pop()).toBe('/api/polls/list?status=closed&startat=0&limit=8'))
      expect(await screen.findByRole('button', { name: 'Hide old polls' })).toBeInTheDocument()
    })

    it('shows why the list could not be loaded', async () => {
      serve(reply({ success: 0, error: 'API requests must be made by the site itself' }))
      await show()
      expect(screen.getByText('API requests must be made by the site itself')).toBeInTheDocument()
    })

    it('says so when the network fails', async () => {
      serve(new Error('offline'))
      await show()
      expect(screen.getByText('Network error: offline')).toBeInTheDocument()
    })
  })

  describe('voting', () => {
    it('needs a choice, posts it and shows the new tally', async () => {
      serve(listing([open]), reply({
        success: 1,
        message: 'Vote recorded successfully',
        poll: { node_id: 12, title: 'Best hat', options: open.options, poll_status: 'current', e2poll_results: ['1', '3'], totalvotes: 4, userVote: 1 }
      }))
      await show({ admin: false, node_id: 8 })
      expect(screen.getByRole('button', { name: 'vote' })).toBeDisabled()

      fireEvent.click(screen.getByRole('radio', { name: 'Fez' }))
      fireEvent.click(screen.getByRole('button', { name: 'vote' }))

      expect(await screen.findByRole('row', { name: 'Fez 3 75.00%' })).toBeInTheDocument()
      expect(screen.getByRole('row', { name: 'Bowler 1 25.00%' })).toBeInTheDocument()
      expect(screen.getByRole('row', { name: 'Total 4 100.00%' })).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'vote' })).toBeNull()
      expect(posts()).toHaveLength(1)
      expect(posts()[0][0]).toBe('/api/poll/vote')
      expect(JSON.parse(posts()[0][1].body)).toEqual({ poll_id: 12, choice: 1 })
    })

    it.each([
      ['a refusal', reply({ success: 0, error: 'You have already voted on this poll', previous_vote: 0 }), 'You have already voted on this poll'],
      ['a poll that has closed', reply({ error: 'This poll is not open for voting', poll_status: 'closed' }, 400), 'This poll is not open for voting'],
      ['a network failure', new Error('offline'), 'Network error: offline']
    ])('shows %s and lets you try again', async (_, answer, text) => {
      serve(listing([open]), answer)
      await show({ admin: false, node_id: 8 })
      fireEvent.click(screen.getByRole('radio', { name: 'Bowler' }))
      fireEvent.click(screen.getByRole('button', { name: 'vote' }))
      expect(await screen.findByText(text)).toBeInTheDocument()
      expect(screen.getByRole('button', { name: 'vote' })).toBeEnabled()
    })
  })

  describe('make current', () => {
    it('is offered only on polls that are not already current', async () => {
      serve(listing([open, poll()]))
      await show()
      expect(screen.getAllByRole('button', { name: 'make current' })).toHaveLength(1)
    })

    it('sends nothing when the confirmation is cancelled', async () => {
      serve(listing([poll()]))
      await show()
      fireEvent.click(screen.getByRole('button', { name: 'make current' }))
      expect(screen.getByRole('dialog')).toHaveTextContent('Make this the current poll? This will close the current poll.')
      answerDialog('Cancel')
      expect(screen.queryByRole('dialog')).toBeNull()
      expect(posts()).toHaveLength(0)
    })

    it('posts the poll and reloads the list', async () => {
      let status = 'new'
      serve(() => listing([poll({ poll_status: status })]), reply({ success: 1, message: 'Poll set as current', poll_id: 11 }))
      await show()
      status = 'current'
      fireEvent.click(screen.getByRole('button', { name: 'make current' }))
      answerDialog('Make Current')
      expect(await screen.findByRole('heading', { name: 'Best soup (current)' })).toBeInTheDocument()
      expect(posts()).toHaveLength(1)
      expect(posts()[0][0]).toBe('/api/polls/set_current')
      expect(JSON.parse(posts()[0][1].body)).toEqual({ poll_id: 11 })
      expect(lists()).toHaveLength(2)
      expect(screen.queryByRole('alert')).toBeNull()
    })

    it.each([
      ['refuses', reply({ success: 0, error: 'Poll not found' }), 'Error: Poll not found'],
      ['is unreachable', new Error('offline'), 'Network error: offline']
    ])('says so beside the poll when the server %s, and the button works again', async (_, answer, text) => {
      serve(listing([poll()]), answer)
      await show()
      fireEvent.click(screen.getByRole('button', { name: 'make current' }))
      answerDialog('Make Current')
      expect(await screen.findByRole('alert')).toHaveTextContent(text)
      expect(await screen.findByRole('button', { name: 'make current' })).toBeEnabled()
    })
  })

  describe('deleting your own vote', () => {
    const voted = { ...open, user_vote: 1 }
    const button = () => screen.getByRole('button', { name: 'Delete my vote (admin)' })

    it('is for admins only', async () => {
      serve(listing([voted]))
      await show({ admin: false, node_id: 8 })
      expect(screen.getByRole('row', { name: 'Total 3 100.00%' })).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'Delete my vote (admin)' })).toBeNull()
    })

    it('sends nothing when the confirmation is cancelled', async () => {
      serve(listing([voted]))
      await show()
      fireEvent.click(button())
      expect(screen.getByRole('dialog')).toHaveTextContent('Delete your vote from this poll?')
      answerDialog('Cancel')
      expect(posts()).toHaveLength(0)
    })

    it('posts your user id and offers the vote again', async () => {
      let current = voted
      serve(() => listing([current]), reply({ success: 1, message: 'Deleted 1 vote(s)', deleted_count: 1, poll_id: 12, new_total: 2 }))
      await show()
      current = { ...open, results: ['1', '1'], totalvotes: 2 }
      fireEvent.click(button())
      answerDialog('Delete')
      expect(await screen.findByRole('button', { name: 'vote' })).toBeInTheDocument()
      expect(posts()[0][0]).toBe('/api/poll/delete_vote')
      expect(JSON.parse(posts()[0][1].body)).toEqual({ poll_id: 12, voter_user: 7 })
    })

    it.each([
      ['a refusal', reply({ success: 0, error: 'voter_user must be a user id' }), 'voter_user must be a user id'],
      ['a network failure', new Error('offline'), 'Network error: offline']
    ])('shows %s and keeps the button working', async (_, answer, text) => {
      serve(listing([voted]), answer)
      await show()
      fireEvent.click(button())
      answerDialog('Delete')
      expect(await screen.findByText(text)).toBeInTheDocument()
      expect(button()).toBeEnabled()
    })
  })

  describe('deleting a poll', () => {
    const openDialog = async () => {
      fireEvent.click(screen.getByRole('button', { name: 'delete' }))
      return screen.findByRole('dialog')
    }

    it('names the poll first, and cancelling sends nothing', async () => {
      serve(listing([poll()]))
      await show()
      const dialog = await openDialog()
      expect(within(dialog).getByText('Best soup')).toBeInTheDocument()
      fireEvent.click(within(dialog).getByRole('button', { name: 'Cancel' }))
      expect(screen.queryByRole('dialog')).toBeNull()
      expect(posts()).toHaveLength(0)
      expect(screen.getByRole('link', { name: 'Best soup' })).toBeInTheDocument()
    })

    it('posts the poll and takes only that one off the list', async () => {
      serve(listing([open, poll()]), reply({ success: 1, message: 'Poll deleted successfully', poll_id: 11 }))
      await show()
      fireEvent.click(screen.getAllByRole('button', { name: 'delete' })[1])
      fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Delete Node' }))
      await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
      expect(screen.queryByRole('link', { name: 'Best soup' })).toBeNull()
      expect(screen.getByRole('link', { name: 'Best hat' })).toBeInTheDocument()
      expect(posts()[0][0]).toBe('/api/polls/delete')
      expect(JSON.parse(posts()[0][1].body)).toEqual({ poll_id: 11 })
    })

    it('can delete a second poll without a reload', async () => {
      const gone = (poll_id) => reply({ success: 1, message: 'Poll deleted successfully', poll_id })
      serve(listing([open, poll()]), gone(12), gone(11))
      await show()
      for (const name of ['Best hat', 'Best soup']) {
        fireEvent.click(screen.getAllByRole('button', { name: 'delete' })[0])
        const button = within(await screen.findByRole('dialog')).getByRole('button', { name: 'Delete Node' })
        expect(button).toBeEnabled()
        fireEvent.click(button)
        await waitFor(() => expect(screen.queryByRole('link', { name })).toBeNull())
      }
      expect(posts().map(([, o]) => JSON.parse(o.body).poll_id)).toEqual([12, 11])
    })

    it.each([
      ['a refusal', reply({ success: 0, error: 'Poll not found' }), 'Poll not found'],
      ['a network failure', new Error('offline'), 'Network error: offline']
    ])('shows %s in the dialog, keeps the poll, and a retry works', async (_, answer, text) => {
      serve(listing([poll()]), answer, reply({ success: 1, message: 'Poll deleted successfully', poll_id: 11 }))
      await show()
      const dialog = await openDialog()
      fireEvent.click(within(dialog).getByRole('button', { name: 'Delete Node' }))
      expect(await within(dialog).findByText(text)).toBeInTheDocument()
      expect(screen.getByRole('link', { name: 'Best soup' })).toBeInTheDocument()

      fireEvent.click(within(dialog).getByRole('button', { name: 'Delete Node' }))
      await waitFor(() => expect(screen.queryByRole('link', { name: 'Best soup' })).toBeNull())
      expect(posts()).toHaveLength(2)
    })
  })
})
