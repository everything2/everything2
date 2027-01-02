import React from 'react'
import { screen, fireEvent, waitFor } from '@testing-library/react'
import { showPage } from '../../test-utils'
import EverythingsMostWanted from './EverythingsMostWanted'

const show = (board, post) => showPage(<EverythingsMostWanted />, '/api/bounties',
  { success: 1, bounties: [], justice_served: [], can_post: 1, has_bounty: 0, bounty_limit: 100, ...board }, post)
const posts = () => global.fetch.mock.calls.filter(([, o]) => o?.method === 'POST')

// API-backed behaviour: actions POST to /api/bounties/* and the read model is
// refreshed from GET /api/bounties (#4198).
describe('EverythingsMostWanted (API-backed)', () => {
  const accepted = () => jest.fn(async () => ({ json: async () => ({ success: 1, message: 'Bounty office acknowledges.' }) }))

  it('posts a new bounty with the entered fields', async () => {
    await show({}, accepted())

    fireEvent.click(screen.getByRole('button', { name: /Add a Bounty/ }))
    fireEvent.change(screen.getByPlaceholderText(/Enter nodeshell title/), { target: { value: 'Some Nodeshell' } })
    fireEvent.change(screen.getByPlaceholderText('0'), { target: { value: '7' } })
    fireEvent.click(screen.getByRole('button', { name: /Post Bounty/ }))

    await waitFor(() => expect(screen.getByText(/Bounty office acknowledges/)).toBeInTheDocument())

    const [[url, options]] = posts()
    expect(url).toBe('/api/bounties')
    expect(JSON.parse(options.body)).toEqual({ outlaw: 'Some Nodeshell', reward: '7', comment: '' })
    // the board is asked for again
    await waitFor(() => expect(global.fetch.mock.calls.filter(([url, o]) => url === '/api/bounties' && o.method === 'GET')).toHaveLength(2))
  })

  it('removes your own bounty', async () => {
    await show({ has_bounty: 1, current_bounty: { outlaw: '[x]', reward: 0 } }, accepted())

    fireEvent.click(screen.getByRole('button', { name: /Just remove it/ }))

    await waitFor(() => expect(posts()[0]?.[0]).toBe('/api/bounties/remove'))
  })

  it('sheriff yanks another user bounty by name', async () => {
    await show({ is_sheriff: 1 }, accepted())

    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'baddie' } })
    fireEvent.click(screen.getByRole('button', { name: /Remove Bounty/ }))

    await waitFor(() => {
      const yank = posts().find(([url]) => url === '/api/bounties/yank')
      expect(yank).toBeTruthy()
      expect(JSON.parse(yank[1].body)).toEqual({ removee: 'baddie' })
    })
  })

  it('keeps the outcome on screen if the board then fails to load', async () => {
    let asked = 0
    await show({ has_bounty: 1, current_bounty: { outlaw: '[x]', reward: 0 } }, accepted())
    const answer = global.fetch
    global.fetch = jest.fn((url, options) => {
      if (options.method === 'GET' && ++asked) return Promise.reject(new Error('offline'))
      return answer(url, options)
    })
    fireEvent.click(screen.getByRole('button', { name: /Just remove it/ }))
    expect(await screen.findByText(/Could not load this page/)).toBeInTheDocument()
    expect(asked).toBe(1)
    expect(screen.getByText(/Bounty office acknowledges/)).toBeInTheDocument()
  })

  it('surfaces an API error', async () => {
    await show({}, jest.fn(async () => ({ json: async () => ({ success: 0, error: 'You are not yet eligible to post bounties.' }) })))
    fireEvent.click(screen.getByRole('button', { name: /Add a Bounty/ }))
    fireEvent.change(screen.getByPlaceholderText(/Enter nodeshell title/), { target: { value: 'X' } })
    fireEvent.click(screen.getByRole('button', { name: /Post Bounty/ }))
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('not yet eligible'))
  })
})

// A member who is neither sheriff nor admin saw a stray "0" above the board (#4873)
describe('EverythingsMostWanted for an ordinary member', () => {
  it('shows no stray 0 and no sheriff tools', async () => {
    const { container } = await show({ can_post: 0, is_sheriff: 0, is_admin: 0 })
    const off = await show({ can_post: false, is_sheriff: false, is_admin: false })
    expect(container.textContent).toBe(off.container.textContent)
    off.unmount()
    expect(screen.queryByText(/authority to delete/)).toBeNull()
    const strays = [...container.querySelector('.emw').childNodes].filter((n) => n.nodeType === 3 && n.textContent.trim() === '0')
    expect(strays).toEqual([])
  })
})
