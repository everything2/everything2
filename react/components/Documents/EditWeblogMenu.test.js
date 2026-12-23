import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import EditWeblogMenu from './EditWeblogMenu'
import fixture from '../../__fixtures__/pagestate/edit_weblog_menu.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EditWeblogMenu (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EditWeblogMenu data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EditWeblogMenu data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// POST /api/weblogmenu/update (Everything::API::weblogmenu::update_settings): true shows a weblog, false hides it.
describe('EditWeblogMenu saving', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const data = {
    type: 'edit_weblog_menu',
    nameifyWeblogs: false,
    weblogs: [
      { node_id: 165580, staticTitle: 'News', dynamicTitle: 'Newsify!', hidden: false },
      { node_id: 114, staticTitle: 'gods', dynamicTitle: 'Godify!', hidden: true },
    ],
  }
  const box = (name) => screen.getByRole('checkbox', { name })
  const saved = 'Settings saved successfully!'

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('starts from the saved settings', () => {
    render(<EditWeblogMenu data={data} />)
    expect(box('News')).toBeChecked()
    expect(box('gods')).not.toBeChecked()
    expect(box(/use dynamic names/i)).not.toBeChecked()
  })

  it('sends every weblog with its new visibility and says it saved', async () => {
    global.fetch.mockResolvedValue(reply({ success: 1 }))
    render(<EditWeblogMenu data={data} />)
    fireEvent.click(box('News'))
    fireEvent.click(box('gods'))
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))

    expect(await screen.findByText(saved)).toBeInTheDocument()
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/weblogmenu/update')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ nameifyWeblogs: false, weblogs: { 165580: false, 114: true } })
    // the boxes stay as they were set
    expect(box('News')).not.toBeChecked()
    expect(box('gods')).toBeChecked()
  })

  it('previews the -ify names and sends the choice', async () => {
    global.fetch.mockResolvedValue(reply({ success: 1 }))
    render(<EditWeblogMenu data={data} />)
    fireEvent.click(box(/use dynamic names/i))
    expect(box('Newsify!')).toBeChecked()
    expect(box('Godify!')).not.toBeChecked()
    expect(screen.queryByRole('checkbox', { name: 'News' })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Changeify!' }))
    await screen.findByText(saved)
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ nameifyWeblogs: true, weblogs: { 165580: true, 114: false } })
  })

  it('locks the button while it saves', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<EditWeblogMenu data={data} />)
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    finish(reply({ success: 1 }))
    await waitFor(() => expect(screen.getByRole('button', { name: 'Submit' })).toBeEnabled())
  })

  it.each([
    ["the server's reason after a refusal", () => Promise.resolve(reply({ success: 0, error: 'Invalid request data' })), 'Invalid request data'],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to server'],
  ])('shows %s, keeps the choices, and can be tried again', async (_, outcome, text) => {
    global.fetch.mockImplementationOnce(outcome).mockResolvedValueOnce(reply({ success: 1 }))
    render(<EditWeblogMenu data={data} />)
    fireEvent.click(box('News'))
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(box('News')).not.toBeChecked()

    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(await screen.findByText(saved)).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('has nothing to configure for a member with no weblogs', () => {
    render(<EditWeblogMenu data={{ weblogs: [], nameifyWeblogs: false }} />)
    expect(screen.getByText(/don't have access to any weblogs/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })
})
