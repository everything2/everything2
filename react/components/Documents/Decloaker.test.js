import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Decloaker from './Decloaker'

// POST /api/chatroom/set_cloaked (Everything::API::chatroom::set_cloaked), on arrival and from the button.
describe('Decloaker requests', () => {
  const reply = (body, status = 200) => ({ ok: status < 400, status, json: async () => body })
  const nowVisible = reply({ success: 1, message: 'You are now visible', cloaked: 0, otherUsersData: { canCloak: true } })
  const nowCloaked = reply({ success: 1, message: 'You are now cloaked', cloaked: 1, otherUsersData: { canCloak: true } })
  const recloak = () => screen.findByRole('button', { name: 'Back into the shadows' })

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('uncloaks once on arrival', async () => {
    global.fetch.mockResolvedValue(nowVisible)
    render(<Decloaker />)
    expect(screen.getByText('Uncloaking...')).toBeInTheDocument()
    expect(await screen.findByText('...like a new-born babe....')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/chatroom/set_cloaked')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ cloaked: 0 })
  })

  it('tells the Other Users list, both ways', async () => {
    const heard = jest.fn()
    window.addEventListener('e2:otherUsersUpdate', heard)
    global.fetch.mockResolvedValueOnce(nowVisible).mockResolvedValueOnce(nowCloaked)
    render(<Decloaker />)
    await waitFor(() => expect(heard).toHaveBeenCalledTimes(1))
    fireEvent.click(await recloak())
    await waitFor(() => expect(heard).toHaveBeenCalledTimes(2))
    window.removeEventListener('e2:otherUsersUpdate', heard)
    expect(heard.mock.calls.map(([event]) => event.detail.cloaked)).toEqual([0, 1])
  })

  it('offers no way back to a member who may not cloak', async () => {
    global.fetch.mockResolvedValue(reply({ success: 1, message: 'You are now visible', cloaked: 0, otherUsersData: { canCloak: false } }))
    render(<Decloaker />)
    expect(await screen.findByText('...like a new-born babe....')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('cloaks again from the button, which then goes away', async () => {
    global.fetch.mockResolvedValueOnce(nowVisible).mockResolvedValueOnce(nowCloaked)
    render(<Decloaker />)
    fireEvent.click(await recloak())
    expect(await screen.findByText('You have faded back into the shadows.')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(2)
    expect(global.fetch.mock.calls[1][0]).toBe('/api/chatroom/set_cloaked')
    expect(JSON.parse(global.fetch.mock.calls[1][1].body)).toEqual({ cloaked: 1 })
    expect(screen.queryByRole('button')).toBeNull()
  })

  it.each([
    // the API still sends this one as a 403 (#3768)
    ['a refusal', () => Promise.resolve(reply({ error: 'You do not have permission to cloak' }, 403)), 'You do not have permission to cloak'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Error: offline'],
  ])('shows the reason after %s to cloak, and the button works again', async (_, outcome, text) => {
    global.fetch.mockResolvedValueOnce(nowVisible).mockImplementationOnce(outcome).mockResolvedValueOnce(nowCloaked)
    render(<Decloaker />)
    fireEvent.click(await recloak())
    expect(await screen.findByText(text)).toBeInTheDocument()
    await waitFor(() => expect(screen.getByRole('button', { name: 'Back into the shadows' })).toBeEnabled())
    fireEvent.click(await recloak())
    expect(await screen.findByText('You have faded back into the shadows.')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'Not today' })), 'Not today'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Error: offline'],
  ])('does not claim to have uncloaked after %s, or keep retrying', async (_, outcome, text) => {
    global.fetch.mockImplementation(outcome)
    render(<Decloaker />)
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.queryByText('...like a new-born babe....')).toBeNull()
    expect(screen.queryByRole('button')).toBeNull()
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })
})
