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

// user.email used to hold 40 characters and prod cut longer addresses off (#4914)
describe('SignUpForm email limit', () => {
  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('takes an address up to 254 characters, in both layouts', () => {
    for (const props of [{ compact: true, showConfirmEmail: false }, {}]) {
      const { container, unmount } = render(<SignUpForm {...props} />)
      const fields = [...container.querySelectorAll('input[type="email"]')]
      expect(fields.length).toBeGreaterThan(0)
      fields.forEach((f) => expect(f.getAttribute('maxlength')).toBe('254'))
      unmount()
    }
  })
})

describe('SignUpForm when something outside fails', () => {
  const change = (placeholder, value) => fireEvent.change(screen.getByPlaceholderText(placeholder), { target: { value } })
  const fill = async () => {
    change('Username', 'new comer')
    change('Password', 'fake-password')
    change('Confirm Password', 'fake-password')
    change('Email', 'newcomer@example.com')
    await act(async () => { jest.advanceTimersByTime(600) })
  }
  const submit = () => act(async () => { fireEvent.submit(document.querySelector('form')) })
  const signups = () => global.fetch.mock.calls.filter(([url]) => url === '/api/signup')

  beforeEach(() => {
    jest.useFakeTimers()
    jest.spyOn(console, 'error').mockImplementation(() => {})
  })
  afterEach(() => {
    jest.useRealTimers()
    jest.restoreAllMocks()
    delete global.fetch
    document.head.querySelectorAll('script[src*="recaptcha"]').forEach((s) => s.remove())
  })

  it("can still sign up when the name couldn't be checked", async () => {
    global.fetch = jest.fn((url) => url === '/api/signup'
      ? Promise.resolve({ ok: true, json: async () => ({ success: 1, username: 'new comer', linkvalid: 7 }) })
      : Promise.reject(new Error('offline')))
    const onSuccess = jest.fn()
    render(<SignUpForm compact showConfirmEmail={false} onSuccess={onSuccess} />)
    await fill()
    expect(screen.getByText(/Couldn't check this name just now/)).toBeInTheDocument()
    expect(screen.getByRole('button')).toBeEnabled()
    await submit()
    expect(onSuccess).toHaveBeenCalledWith({ username: 'new comer', linkValid: 7, email: 'newcomer@example.com' })
  })

  it('says what to do when reCAPTCHA is blocked', async () => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ available: 1 }) }))
    render(<SignUpForm compact showConfirmEmail={false} useRecaptcha recaptchaKey="fake-site-key" />)
    await fill()
    fireEvent.error(document.head.querySelector('script[src*="recaptcha"]'))
    await submit()
    expect(signups()).toHaveLength(0)
    expect(screen.getByText(/allow google.com and gstatic.com here, then reload/)).toBeInTheDocument()
  })
})
