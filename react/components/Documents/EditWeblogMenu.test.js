import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage } from '../../test-utils'
import EditWeblogMenu from './EditWeblogMenu'

const post = jest.fn()
const show = async (answer) => {
  mockPage('/api/weblogmenu', { success: 1, ...answer }, post)
  const view = render(<EditWeblogMenu />)
  await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

// POST /api/weblogmenu/update (Everything::API::weblogmenu::update_settings): true shows a weblog, false hides it.
describe('EditWeblogMenu saving', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const data = {
    nameifyWeblogs: false,
    weblogs: [
      { node_id: 165580, staticTitle: 'News', dynamicTitle: 'Newsify!', hidden: false },
      { node_id: 114, staticTitle: 'gods', dynamicTitle: 'Godify!', hidden: true },
    ],
  }
  const box = (name) => screen.getByRole('checkbox', { name })
  const saved = 'Settings saved successfully!'

  it('starts from the saved settings', async () => {
    await show(data)
    expect(box('News')).toBeChecked()
    expect(box('gods')).not.toBeChecked()
    expect(box(/use dynamic names/i)).not.toBeChecked()
  })

  it('sends every weblog with its new visibility and says it saved', async () => {
    post.mockResolvedValue(reply({ success: 1 }))
    await show(data)
    fireEvent.click(box('News'))
    fireEvent.click(box('gods'))
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))

    expect(await screen.findByText(saved)).toBeInTheDocument()
    const [url, opts] = post.mock.calls[0]
    expect(url).toBe('/api/weblogmenu/update')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ nameifyWeblogs: false, weblogs: { 165580: false, 114: true } })
    // the boxes stay as they were set
    expect(box('News')).not.toBeChecked()
    expect(box('gods')).toBeChecked()
  })

  it('previews the -ify names and sends the choice', async () => {
    post.mockResolvedValue(reply({ success: 1 }))
    await show(data)
    fireEvent.click(box(/use dynamic names/i))
    expect(box('Newsify!')).toBeChecked()
    expect(box('Godify!')).not.toBeChecked()
    expect(screen.queryByRole('checkbox', { name: 'News' })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Changeify!' }))
    await screen.findByText(saved)
    expect(JSON.parse(post.mock.calls[0][1].body)).toEqual({ nameifyWeblogs: true, weblogs: { 165580: true, 114: false } })
  })

  it('locks the button while it saves', async () => {
    let finish
    post.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    await show(data)
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    finish(reply({ success: 1 }))
    await waitFor(() => expect(screen.getByRole('button', { name: 'Submit' })).toBeEnabled())
  })

  it.each([
    ["the server's reason after a refusal", () => Promise.resolve(reply({ success: 0, error: 'Invalid request data' })), 'Invalid request data'],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to server'],
  ])('shows %s, keeps the choices, and can be tried again', async (_, outcome, text) => {
    post.mockImplementationOnce(outcome).mockResolvedValueOnce(reply({ success: 1 }))
    await show(data)
    fireEvent.click(box('News'))
    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(box('News')).not.toBeChecked()

    fireEvent.click(screen.getByRole('button', { name: 'Submit' }))
    expect(await screen.findByText(saved)).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('has nothing to configure for a member with no weblogs', async () => {
    await show({ weblogs: [], nameifyWeblogs: false })
    expect(screen.getByText(/don't have access to any weblogs/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })
})

it("shows the API's reason when it refuses", async () => {
  const { container } = await show({ success: 0, error: 'Login required' })
  expect(container).toHaveTextContent('Login required')
  expect(screen.queryByRole('button')).toBeNull()
})
