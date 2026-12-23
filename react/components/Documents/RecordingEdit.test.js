import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import RecordingEdit from './RecordingEdit'
import fixture from '../../__fixtures__/pagestate/recording_edit.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
// Edit view requires auth; fixture captured as logged-in user via displaytype=edit.
describe('RecordingEdit (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<RecordingEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<RecordingEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Saving goes to POST /api/recordings/:id (#4779)
describe('RecordingEdit saving', () => {
  const recording = {
    node_id: 2214991,
    title: 'Old home, read aloud',
    link: 'https://example.com/old.mp3',
    read_by: { node_id: 5, title: 'Reader' },
    recording_of: { node_id: 9, title: 'old home (thing)', author: { node_id: 6, title: 'Mover' } },
    appears_in: { node_id: 7, title: 'Podcast one' },
  }
  const page = (o = {}) => render(<RecordingEdit data={{ type: 'recording_edit', is_admin: 0, recording: { ...recording, ...o } }} />)
  const reply = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
  const saved = { success: 1, message: 'Recording updated', node_id: 2214991, updated_fields: ['title', 'link', 'read_by', 'recording_of'] }
  const saves = () => global.fetch.mock.calls.filter(([url]) => url.startsWith('/api/recordings/'))
  const type = (field, value) => fireEvent.change(field, { target: { value } })
  const reader = () => screen.getByPlaceholderText('Search for user...')
  const author = () => screen.getByPlaceholderText('Search for author...')
  const writeup = () => screen.getByPlaceholderText(/e2nodes with writeups by this author|Select author first/)
  const save = () => fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }))

  // The two search boxes look names up as you type; saves get the given answers in turn
  const server = (...answers) => {
    global.fetch = jest.fn((url) => {
      if (url.startsWith('/api/node_search')) return reply({ success: 1, results: [], count: 0 })
      const answer = answers.shift()
      return answer instanceof Error ? Promise.reject(answer) : reply(answer)
    })
  }

  afterEach(() => { delete global.fetch })

  it('sends every field, and shows the reader as the server spells it', async () => {
    server({ ...saved, read_by: { node_id: 8, title: 'NewReader' } })
    page()
    type(screen.getByDisplayValue('Old home, read aloud'), 'New title')
    type(screen.getByPlaceholderText('https://...'), 'https://example.com/new.mp3')
    type(reader(), 'newreader')
    save()

    expect(await screen.findByText('Recording saved successfully!')).toBeInTheDocument()
    expect(saves()).toHaveLength(1)
    const [url, options] = saves()[0]
    expect(url).toBe('/api/recordings/2214991')
    expect(options.method).toBe('POST')
    expect(JSON.parse(options.body)).toEqual({
      title: 'New title',
      link: 'https://example.com/new.mp3',
      read_by_name: 'newreader',
      writeup_author: 'Mover',
      writeup_title: 'old home', // without the writeup type
    })
    expect(reader()).toHaveValue('NewReader')
  })

  it('fills the reader, author and writeup from the search suggestions', async () => {
    global.fetch = jest.fn((url) => {
      if (url.includes('scope=e2nodes')) return reply({ success: 1, results: [{ node_id: 31, title: 'new home', type: 'e2node' }] })
      if (url.includes('q=rea')) return reply({ success: 1, results: [{ node_id: 8, title: 'Reader Two', type: 'user' }] })
      if (url.includes('q=au')) return reply({ success: 1, results: [{ node_id: 10, title: 'Author & Co', type: 'user' }] })
      return reply({ ...saved, read_by: { node_id: 8, title: 'Reader Two' } })
    })
    page({ read_by: null, recording_of: null })
    type(reader(), 'rea')
    fireEvent.click(await screen.findByText('Reader Two'))
    type(author(), 'au')
    fireEvent.click(await screen.findByText('Author & Co'))
    type(writeup(), 'new')
    fireEvent.click(await screen.findByText('new home'))

    const searches = global.fetch.mock.calls.map(([url]) => url)
    expect(searches).toContain('/api/node_search?q=rea&scope=users&limit=10')
    expect(searches).toContain('/api/node_search?q=new&scope=e2nodes&limit=10&author=Author%20%26%20Co')
    save()
    await screen.findByText('Recording saved successfully!')
    expect(JSON.parse(saves()[0][1].body)).toMatchObject({
      read_by_name: 'Reader Two', writeup_author: 'Author & Co', writeup_title: 'new home',
    })
  })

  it('sends empty names when the reader and writeup are cleared', async () => {
    server({ ...saved, read_by: null, recording_of: null })
    page()
    type(reader(), '')
    type(author(), '') // takes the writeup's title with it
    expect(writeup()).toHaveValue('')
    save()
    await screen.findByText('Recording saved successfully!')
    expect(JSON.parse(saves()[0][1].body)).toMatchObject({ read_by_name: '', writeup_author: '', writeup_title: '' })
    expect(reader()).toHaveValue('')
  })

  it("shows the server's reason, keeps what was typed, and clears the reason on the next edit", async () => {
    server({ success: 0, error: "Reader 'nobody' not found" })
    page()
    type(reader(), 'nobody')
    save()
    expect(await screen.findByText("Reader 'nobody' not found")).toBeInTheDocument()
    expect(screen.queryByText('Recording saved successfully!')).toBeNull()
    expect(reader()).toHaveValue('nobody')
    type(reader(), 'Reader')
    expect(screen.queryByText("Reader 'nobody' not found")).toBeNull()
  })

  it('reports a network failure and can save again', async () => {
    server(new Error('offline'), { ...saved, read_by: recording.read_by })
    page()
    save()
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    expect(await screen.findByText(/Network error: offline/)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Save Changes' })).toBeEnabled()
    save()
    expect(await screen.findByText('Recording saved successfully!')).toBeInTheDocument()
    expect(saves()).toHaveLength(2)
  })

  it('asks for an author before a writeup title', () => {
    server()
    page({ recording_of: null })
    expect(writeup()).toBeDisabled()
    type(author(), 'Mover')
    expect(writeup()).toBeEnabled()
  })
})
