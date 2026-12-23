import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Decloaker from './Decloaker'
import fixture from '../../__fixtures__/pagestate/decloaker.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('Decloaker (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Decloaker data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Decloaker data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// #4873: no stray "0" for guests; recloak only for members who can cloak
describe('Decloaker', () => {
  const { waitFor, screen } = require('@testing-library/react')
  afterEach(() => { delete global.fetch })

  it('shows guests the message and nothing else (no stray 0)', () => {
    const { container } = render(<Decloaker data={{ success: 0, message: 'The Treaty of Algeron prohibits your presence.' }} />)
    const paras = [...container.querySelectorAll('p')].map((p) => p.textContent)
    expect(paras).toHaveLength(2)
    expect(container.textContent).not.toMatch(/0$/)
  })

  it.each([
    [1, 'offers', 1],
    [0, 'does not offer', 0],
  ])('when can_cloak is %s it %s "Back into the shadows"', async (canCloak, _, buttons) => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1 }) })
    render(<Decloaker data={{ success: 1, can_cloak: canCloak, message: 'Uncloaking...' }} />)
    await waitFor(() => expect(screen.getByText('...like a new-born babe....')).toBeInTheDocument())
    expect(screen.queryAllByRole('button', { name: 'Back into the shadows' })).toHaveLength(buttons)
  })
})

// POST /api/chatroom/set_cloaked (Everything::API::chatroom::set_cloaked), on arrival and from the button.
describe('Decloaker requests', () => {
  const reply = (body, status = 200) => ({ ok: status < 400, status, json: async () => body })
  const nowVisible = reply({ success: 1, message: 'You are now visible', cloaked: 0, otherUsersData: {} })
  const nowCloaked = reply({ success: 1, message: 'You are now cloaked', cloaked: 1, otherUsersData: {} })
  const member = { success: 1, can_cloak: 1, message: 'Uncloaking...' }
  const recloak = () => screen.findByRole('button', { name: 'Back into the shadows' })

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('uncloaks once on arrival', async () => {
    global.fetch.mockResolvedValue(nowVisible)
    render(<Decloaker data={member} />)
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
    render(<Decloaker data={member} />)
    await waitFor(() => expect(heard).toHaveBeenCalledTimes(1))
    fireEvent.click(await recloak())
    await waitFor(() => expect(heard).toHaveBeenCalledTimes(2))
    window.removeEventListener('e2:otherUsersUpdate', heard)
    expect(heard.mock.calls.map(([event]) => event.detail.cloaked)).toEqual([0, 1])
  })

  it('asks for nothing when the visitor is not signed in', () => {
    render(<Decloaker data={{ success: 0, message: 'The Treaty of Algeron prohibits your presence.' }} />)
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('cloaks again from the button, which then goes away', async () => {
    global.fetch.mockResolvedValueOnce(nowVisible).mockResolvedValueOnce(nowCloaked)
    render(<Decloaker data={member} />)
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
    render(<Decloaker data={member} />)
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
    render(<Decloaker data={member} />)
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.queryByText('...like a new-born babe....')).toBeNull()
    expect(screen.queryByRole('button')).toBeNull()
    expect(global.fetch).toHaveBeenCalledTimes(1)
  })
})
