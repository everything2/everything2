import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import SignUpForm from './SignUpForm'

// The sign-in modal's sign up form says which rule a username breaks (#4693)
describe('SignUpForm username messages', () => {
  const typeName = async (name) => {
    const field = screen.getByPlaceholderText('Username')
    field.removeAttribute('maxlength')
    fireEvent.change(field, { target: { value: name } })
    await act(async () => { jest.advanceTimersByTime(600) })
  }

  beforeEach(() => { jest.useFakeTimers(); global.fetch = jest.fn() })
  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  it('says a name is too long', async () => {
    render(<SignUpForm compact showConfirmEmail={false} />)
    await typeName('b'.repeat(21))
    expect(screen.getByText('Usernames can be at most 20 characters')).toBeInTheDocument()
    expect(screen.queryByText(/invalid characters/)).toBeNull()
  })

  it('says spaces and underscores cannot be mixed', async () => {
    render(<SignUpForm compact showConfirmEmail={false} />)
    await typeName('my_name is')
    expect(screen.getByText("Usernames can't mix spaces and underscores")).toBeInTheDocument()
  })

  it('says why in the full layout too, which used to show only a red border', async () => {
    const { container } = render(<SignUpForm />)
    const field = container.querySelector('input[type="text"]')
    fireEvent.change(field, { target: { value: 'two  spaces' } })
    await act(async () => { jest.advanceTimersByTime(600) })
    expect(screen.getByText("Usernames can't have two spaces in a row")).toBeInTheDocument()
  })
})
