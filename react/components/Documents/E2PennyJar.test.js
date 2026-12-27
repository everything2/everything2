import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import E2PennyJar from './E2PennyJar'

// What the jar holds comes first, then the answer to a give or a take
const show = async (pennies_in_jar, user, answer) => {
  mockApi({ '/api/e2_penny_jar': { success: 1, pennies_in_jar }, '/api/e2_penny_jar/give': answer, '/api/e2_penny_jar/take': answer })
  render(<E2PennyJar user={user} />)
  await screen.findByRole('button', { name: /give!/i })
}

// Interaction coverage (#4453): give/take moved to POST /api/e2_penny_jar/give|take,
// so the component fetches and updates the count/GP/message in place -- no more
// throwaway-form full-page POST.
describe('E2PennyJar interaction (#4453)', () => {
  afterEach(() => {
    jest.restoreAllMocks()
    delete global.fetch
  })

  const member = { gp: 5, gpOptOut: false }

  it('give posts to /give and updates jar count + GP in place', async () => {
    await show(3, member, { success: 1, message: 'You gave a penny to the jar!', pennies_in_jar: 4, user_gp: 4 })
    fireEvent.click(screen.getByRole('button', { name: /give!/i }))
    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/e2_penny_jar/give', expect.objectContaining({ method: 'POST' }))
    )
    await waitFor(() => expect(screen.getByText(/You gave a penny to the jar!/)).toBeInTheDocument())
    expect(screen.getByText(/currently 4 pennies/)).toBeInTheDocument()
    expect(screen.getByText(/4 GP/)).toBeInTheDocument()
  })

  it('take posts to /take and updates jar count + GP in place', async () => {
    await show(3, member, { success: 1, message: 'You took a penny from the jar!', pennies_in_jar: 2, user_gp: 6 })
    fireEvent.click(screen.getByRole('button', { name: /take!/i }))
    await waitFor(() =>
      expect(global.fetch).toHaveBeenCalledWith('/api/e2_penny_jar/take', expect.objectContaining({ method: 'POST' }))
    )
    await waitFor(() => expect(screen.getByText(/You took a penny from the jar!/)).toBeInTheDocument())
    expect(screen.getByText(/currently 2 pennies/)).toBeInTheDocument()
  })

  it('renders a soft guard message from the API without breaking state', async () => {
    await show(3, member, { success: 0, message: 'Sorry, you do not have any GP to give!', pennies_in_jar: 3, user_gp: 0 })
    fireEvent.click(screen.getByRole('button', { name: /give!/i }))
    await waitFor(() => expect(screen.getByText(/do not have any GP to give/i)).toBeInTheDocument())
  })

  it('disables the give button when the user has no GP', async () => {
    await show(3, { gp: 0 })
    expect(screen.getByRole('button', { name: /give!/i })).toBeDisabled()
  })

  it('shows the donate prompt with Give still available when the jar is empty (#4873)', async () => {
    await show(0, { gp: 5 })
    expect(screen.getByText(/donate one/i)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /give!/i })).toBeEnabled()
  })

  it('turns away a member who opted out of GP, with no controls', () => {
    const fetch = mockApi()
    const { container } = render(<E2PennyJar user={{ gp: 5, gpOptOut: true }} />)
    expect(container.textContent).toBe('Sorry, it seems you are not interested in pennies right now.')
    expect(screen.queryByRole('button')).toBeNull()
    expect(fetch).not.toHaveBeenCalled()
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/e2_penny_jar': { success: 0, error: 'You must be logged in to touch the pennies.' } })
    render(<E2PennyJar user={{}} />)
    expect(await screen.findByText('You must be logged in to touch the pennies.')).toBeInTheDocument()
  })
})

// An empty jar hid the Give button too, so nobody could refill it (#4873)
describe('E2PennyJar when empty', () => {
  afterEach(() => { jest.restoreAllMocks(); delete global.fetch })

  it('keeps Give (and disables Take) so the jar can be refilled', async () => {
    await show(0, { gp: 5 }, { success: 1, message: 'You gave a penny to the jar!', pennies_in_jar: 1, user_gp: 4 })
    expect(screen.getByText(/no more pennies in the jar/)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /take!/i })).toBeDisabled()
    fireEvent.click(screen.getByRole('button', { name: /give!/i }))
    await waitFor(() => expect(screen.getByText(/currently 1 penny in/)).toBeInTheDocument())
    expect(screen.getByText(/Oh look! It's a jar of pennies!/)).toBeInTheDocument()
  })
})
