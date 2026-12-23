import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import PodcastEdit from './PodcastEdit'
import fixture from '../../__fixtures__/pagestate/podcast_edit.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
// Edit view requires auth; fixture captured as logged-in user via displaytype=edit.
describe('PodcastEdit (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<PodcastEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<PodcastEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('PodcastEdit saving', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const podcast = {
    node_id: 700,
    title: 'Episode 1',
    description: 'First one',
    link: 'https://example.com/1.mp3',
    pubdate: '2026-06-09 20:17:22',
    author: { node_id: 5, title: 'podpeople' }
  }
  const show = (recordings = []) => render(<PodcastEdit data={{ type: 'podcast_edit', podcast, recordings, is_admin: 1 }} />)
  const saved = reply({ success: 1, message: 'Podcast updated', node_id: 700, updated_fields: ['title', 'link', 'description', 'pubdate'] })
  const retype = (from, to) => fireEvent.change(screen.getByDisplayValue(from), { target: { value: to } })
  const save = () => fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }))

  const href = window.location.href
  afterEach(() => {
    delete global.fetch
    window.location.href = href
  })

  it('posts every field as edited and says it saved', async () => {
    global.fetch = jest.fn().mockResolvedValue(saved)
    show()
    retype('Episode 1', 'Episode One')
    retype('https://example.com/1.mp3', 'https://example.com/one.mp3')
    retype('First one', 'The first')
    fireEvent.change(screen.getByPlaceholderText('Select publication date/time...'), { target: { value: '2026-07-01 08:00:00' } })
    save()

    expect(await screen.findByText('Podcast saved successfully!')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/podcasts/700')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({
      title: 'Episode One',
      link: 'https://example.com/one.mp3',
      description: 'The first',
      pubdate: '2026-07-01 08:00:00'
    })
  })

  it('takes the "saved" message away once you edit again', async () => {
    global.fetch = jest.fn().mockResolvedValue(saved)
    show()
    save()
    await screen.findByText('Podcast saved successfully!')
    fireEvent.change(screen.getByDisplayValue('First one'), { target: { value: 'First one!' } })
    expect(screen.queryByText('Podcast saved successfully!')).toBeNull()
  })

  it('takes no second press while saving', async () => {
    let answer
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    show()
    save()
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    answer(saved)
    expect(await screen.findByText('Podcast saved successfully!')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'Link must be a web address (http:// or https://)' })), 'Link must be a web address (http:// or https://)'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Network error: offline']
  ])('shows %s, keeps the edits, and saving again works', async (_, answer, text) => {
    global.fetch = jest.fn().mockImplementationOnce(answer).mockResolvedValue(saved)
    show()
    retype('Episode 1', 'Episode One')
    save()
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.getByDisplayValue('Episode One')).toBeInTheDocument()
    save()
    expect(await screen.findByText('Podcast saved successfully!')).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('links each recording to its own edit page', () => {
    show([{ node_id: 801, title: 'Reading', link: '', read_by: null, recording_of: null }])
    expect(screen.getByRole('heading', { name: 'Recordings (1)' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'edit' })).toHaveAttribute('href', '/?node_id=801&displaytype=edit')
  })

  describe('adding a recording', () => {
    const title = () => screen.getByPlaceholderText('Recording title')
    const create = () => screen.getByRole('button', { name: 'create' })

    it('needs a title', () => {
      global.fetch = jest.fn()
      show()
      expect(create()).toBeDisabled()
      fireEvent.change(title(), { target: { value: '   ' } })
      expect(create()).toBeDisabled()
      fireEvent.submit(title().form)
      expect(global.fetch).not.toHaveBeenCalled()
    })

    it("posts it for this podcast and goes to the recording's edit page", async () => {
      global.fetch = jest.fn().mockResolvedValue(
        reply({ success: 1, message: 'Recording created', node_id: 802, title: 'New reading', appears_in: 700 })
      )
      show()
      fireEvent.change(title(), { target: { value: ' New reading ' } })
      fireEvent.click(create())
      await waitFor(() => expect(window.location.href).toBe('/?node_id=802&displaytype=edit'))
      const [url, opts] = global.fetch.mock.calls[0]
      expect(url).toBe('/api/recordings')
      expect(opts.method).toBe('POST')
      expect(JSON.parse(opts.body)).toEqual({ title: 'New reading', appears_in: 700 })
    })

    it.each([
      ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'A recording with this title already exists' })), 'A recording with this title already exists'],
      ['a network failure', () => Promise.reject(new Error('offline')), 'Network error: offline']
    ])('shows %s, stays here, and the button works again', async (_, answer, text) => {
      global.fetch = jest.fn(answer)
      show()
      fireEvent.change(title(), { target: { value: 'Reading' } })
      fireEvent.click(create())
      expect(await screen.findByText(text)).toBeInTheDocument()
      expect(window.location.href).toBe(href)
      expect(title()).toHaveValue('Reading')
      expect(create()).toBeEnabled()
    })
  })
})
