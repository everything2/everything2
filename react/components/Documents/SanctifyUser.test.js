import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage } from '../../test-utils'
import SanctifyUser from './SanctifyUser'

const post = jest.fn()
const show = async (answer) => {
  mockPage('/api/sanctify/status', { success: 1, ...answer }, post)
  const view = render(<SanctifyUser />)
  await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
  return view
}

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

// API-backed behaviour: the form POSTs to /api/sanctify/give and the UI reflects
// the new GP balance on success / surfaces the error on failure (#4198).
describe('SanctifyUser (API-backed)', () => {
  // A user permitted to sanctify: form renders.
  const canSanctifyData = { canSanctify: true, reason: '', gp: 50, level: 12, sanctifyAmount: 10, minLevel: 11, gpOptOut: false }

  it.each([
    ['You must be at least Level 11 to sanctify users.', /The Pope or something\?Sorry, but you will have to come back when you reach Level 11\./],
    ['You need at least 10 GP to sanctify a user.', /Sorry, but you don't have at least 10 GP to give away\./],
    ['You have opted out of the GP system.', /only be used by people who have opted in to the GP system/],
  ])('has no form when the API says: %s', async (reason, text) => {
    const { container } = await show({ ...canSanctifyData, canSanctify: false, reason })
    expect(container.textContent).toMatch(text)
    expect(screen.queryByRole('button', { name: /Sanctify/ })).toBeNull()
  })

  it('keeps the form after giving the last of it', async () => {
    post.mockResolvedValue({ json: async () => ({ success: 1, message: 'Done.', newGP: 5 }) })
    await show({ ...canSanctifyData, gp: 15 })
    expect(screen.getByText('You currently have: 15 GP')).toBeInTheDocument()
    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: 'bob' } })
    fireEvent.click(screen.getByRole('button', { name: /Sanctify/ }))
    expect(await screen.findByText('You currently have: 5 GP')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /Sanctify/ })).toBeInTheDocument()
  })

  it('POSTs the recipient + anonymous flag and renders the success balance', async () => {
    (post.mockResolvedValue({
      json: async () => ({ success: 1, message: 'You gave 10 GP to bob.', newGP: 40 })
    }))

    await show(canSanctifyData)

    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: '  bob  ' } })
    fireEvent.click(screen.getByLabelText('Remain anonymous'))
    fireEvent.click(screen.getByRole('button', { name: /Sanctify/ }))

    await waitFor(() => expect(screen.getByText(/You gave 10 GP to bob\./)).toBeInTheDocument())

    // correct request shape: recipient trimmed, anonymous true
    const [url, opts] = post.mock.calls[0]
    expect(url).toBe('/api/sanctify/give')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ recipient: 'bob', anonymous: true })

    // the new GP balance from the API surfaces in the followup
    expect(screen.getByText(/Would you like to sanctify someone else/)).toBeInTheDocument()
    expect(screen.getByText('40 GP')).toBeInTheDocument()
  })

  it('dispatches an e2:userUpdate event carrying the new GP on success', async () => {
    post.mockResolvedValue({
      json: async () => ({ success: 1, message: 'Done.', newGP: 25 })
    })
    const listener = jest.fn()
    window.addEventListener('e2:userUpdate', listener)

    await show(canSanctifyData)
    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: 'carol' } })
    fireEvent.click(screen.getByRole('button', { name: /Sanctify/ }))

    await waitFor(() => expect(listener).toHaveBeenCalled())
    expect(listener.mock.calls[0][0].detail).toEqual({ gp: 25 })
    window.removeEventListener('e2:userUpdate', listener)
  })

  it('surfaces the API error and leaves the form intact', async () => {
    post.mockResolvedValue({
      json: async () => ({ success: 0, error: 'That user does not exist.' })
    })

    await show(canSanctifyData)
    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: 'ghost' } })
    fireEvent.click(screen.getByRole('button', { name: /Sanctify/ }))

    await waitFor(() => expect(screen.getByText('That user does not exist.')).toBeInTheDocument())
    // still on the form, no success followup
    expect(screen.queryByText(/Would you like to sanctify someone else/)).toBeNull()
  })

  it('reports a network failure with the generic message', async () => {
    post.mockRejectedValue(new Error('boom'))

    await show(canSanctifyData)
    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: 'dave' } })
    fireEvent.click(screen.getByRole('button', { name: /Sanctify/ }))

    await waitFor(() =>
      expect(screen.getByText('An error occurred. Please try again.')).toBeInTheDocument()
    )
  })
})
