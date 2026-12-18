import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import PendingEmailNotice from './PendingEmailNotice'

// A new email address waiting for confirmation (#4908)
describe('PendingEmailNotice', () => {
  afterEach(() => { delete global.fetch })

  it('shows nothing when no change is waiting', () => {
    const { container } = render(<PendingEmailNotice email="" />)
    expect(container.textContent).toBe('')
  })

  it('names the address the link went to', () => {
    render(<PendingEmailNotice email="new@example.org" />)
    expect(screen.getByRole('status')).toHaveTextContent('we sent a link to new@example.org')
  })

  it('cancels the change through the API', async () => {
    global.fetch = jest.fn().mockResolvedValue({ json: async () => ({ success: 1 }) })
    const onCancelled = jest.fn()
    render(<PendingEmailNotice email="new@example.org" onCancelled={onCancelled} />)
    fireEvent.click(screen.getByRole('button', { name: 'Cancel this change' }))
    await waitFor(() => expect(onCancelled).toHaveBeenCalled())
    expect(global.fetch).toHaveBeenCalledWith('/api/user/cancel_email_change', expect.objectContaining({ method: 'POST' }))
  })

  it('says so when cancelling fails', async () => {
    global.fetch = jest.fn().mockResolvedValue({ json: async () => ({ success: 0, error: 'You must be signed in.' }) })
    const onCancelled = jest.fn()
    render(<PendingEmailNotice email="new@example.org" onCancelled={onCancelled} />)
    fireEvent.click(screen.getByRole('button', { name: 'Cancel this change' }))
    expect(await screen.findByText('You must be signed in.')).toBeInTheDocument()
    expect(onCancelled).not.toHaveBeenCalled()
  })
})
