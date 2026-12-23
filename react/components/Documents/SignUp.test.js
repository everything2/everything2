import React from 'react'
import { render } from '@testing-library/react'
import SignUp from './SignUp'
import fixture from '../../__fixtures__/pagestate/sign_up.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('SignUp (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SignUp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SignUp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Signed-in members got the whole Sign Up form (#4875)
describe('SignUp when already signed in', () => {
  it('says so instead of showing the form', () => {
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={{ node_id: 5, title: 'member', guest: false }} />)
    expect(container.querySelector('form')).toBeNull()
    expect(container.textContent).toContain("You're already signed in as member.")
  })
  it('shows guests the form', () => {
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={{ node_id: 779713, title: 'Guest User', guest: true }} />)
    expect(container.querySelector('form')).not.toBeNull()
  })
})

// The username field says which rule a name breaks (#4693)
describe('SignUp username messages', () => {
  const { act, fireEvent, screen } = require('@testing-library/react')
  const guest = { node_id: 779713, title: 'Guest User', guest: true }
  const typeName = async (container, name) => {
    const field = container.querySelector('input[type="text"]')
    field.removeAttribute('maxlength') // as a pasted or scripted value can
    fireEvent.change(field, { target: { value: name } })
    await act(async () => { jest.advanceTimersByTime(600) })
  }

  beforeEach(() => { jest.useFakeTimers() })
  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  it('says a name is too long, without asking the server', async () => {
    global.fetch = jest.fn()
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={guest} />)
    await typeName(container, 'a'.repeat(21))
    expect(screen.getByText('Usernames can be at most 20 characters')).toBeInTheDocument()
    expect(screen.queryByText(/invalid characters/)).toBeNull()
    expect(global.fetch).not.toHaveBeenCalledWith(expect.stringContaining('/api/user/available/'))
  })

  it('lists the characters that are not allowed', async () => {
    global.fetch = jest.fn()
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={guest} />)
    await typeName(container, 'test<user>')
    expect(screen.getByText("Usernames can't contain [ ] < > & { } | / or \\")).toBeInTheDocument()
  })

  it("shows the server's reason when only the server objects", async () => {
    global.fetch = jest.fn((url) => Promise.resolve({
      ok: true,
      json: () => Promise.resolve(String(url).includes('/api/user/available/')
        ? { available: 0, reason: 'invalid_format', problem: 'some_new_rule', message: 'Not that one' }
        : {}),
    }))
    const { container } = render(<SignUp data={{ type: 'sign_up' }} user={guest} />)
    await typeName(container, 'fine looking')
    expect(await screen.findByText('Not that one')).toBeInTheDocument()
  })
})

// user.email used to hold 40 characters and prod cut longer addresses off (#4914)
describe('SignUp email limit', () => {
  it('takes an address up to 254 characters in both email fields', () => {
    const { container } = render(<SignUp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    const fields = [...container.querySelectorAll('input[type="email"]')]
    expect(fields).toHaveLength(2)
    fields.forEach((f) => expect(f.getAttribute('maxlength')).toBe('254'))
  })
})

// Signing up goes to POST /api/signup (#4779). Everything here is made up: no real reCAPTCHA.
describe('SignUp submitting', () => {
  const { act, fireEvent, screen } = require('@testing-library/react')
  const guest = { node_id: 779713, title: 'Guest User', guest: true }
  const newcomer = { username: 'new comer', password: 'fake-password', email: 'newcomer@example.com' }
  const reply = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
  const refusal = (error, message, rest = {}) => ({ success: 0, error, message, ...rest })
  const created = { success: 1, username: 'new comer', linkvalid: 7 }
  const signups = () => global.fetch.mock.calls.filter(([url]) => url === '/api/signup')
  const button = () => screen.getByRole('button', { name: 'Create new account' })
  const type = (label, value) => fireEvent.change(screen.getByLabelText(label), { target: { value } })
  const page = (o = {}) => render(<SignUp data={{ ...fixture.contentData, ...o }} user={guest} />)
  const settle = () => act(async () => { jest.advanceTimersByTime(600) })
  const submit = () => act(async () => { fireEvent.click(button()) })

  // Names are available unless said otherwise; sign ups get the given answers in turn
  const server = (answers = [], available = { available: 1 }) => {
    global.fetch = jest.fn((url) => {
      if (url.startsWith('/api/user/available/')) return reply(available)
      const answer = answers.shift()
      return answer instanceof Error ? Promise.reject(answer) : reply(answer)
    })
  }
  const fill = async (o = {}) => {
    const who = { ...newcomer, ...o }
    type(/^username/i, who.username)
    type(/^password/i, who.password)
    type(/^confirm password/i, who.confirmPassword ?? who.password)
    type(/^email address/i, who.email)
    type(/^confirm email/i, who.confirmEmail ?? who.email)
    await settle()
  }

  beforeEach(() => { jest.useFakeTimers() })
  afterEach(() => {
    jest.useRealTimers()
    jest.restoreAllMocks()
    delete global.fetch
    delete window.grecaptcha
    document.head.querySelectorAll('script[src*="recaptcha"]').forEach((s) => s.remove())
  })

  it('checks the name, creates the account and says to look for the email', async () => {
    server([created])
    page()
    await fill()
    expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/user/available/new%20comer'])
    await submit()

    expect(signups()).toHaveLength(1)
    const options = signups()[0][1]
    expect(options.method).toBe('POST')
    expect(JSON.parse(options.body)).toEqual({ ...newcomer, recaptcha_token: '' })
    expect(screen.getByRole('heading', { name: 'Welcome to Everything2, new comer' })).toBeInTheDocument()
    expect(screen.getByText(/This link will expire in 7 days/)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('keeps the button off until every field agrees', async () => {
    server()
    page()
    expect(button()).toBeDisabled()
    await fill({ confirmPassword: 'other-password' })
    expect(button()).toBeDisabled()
    type(/^confirm password/i, newcomer.password)
    expect(button()).toBeEnabled()
    type(/^confirm email/i, 'someone@example.com')
    expect(button()).toBeDisabled()
    fireEvent.click(button())
    expect(signups()).toHaveLength(0)
  })

  it("won't send a name that is taken", async () => {
    server([], { available: 0, username: newcomer.username })
    page()
    await fill()
    expect(screen.getByText('Username is already taken')).toBeInTheDocument()
    expect(button()).toBeDisabled()
    fireEvent.click(button())
    expect(signups()).toHaveLength(0)
  })

  it("won't send an address without a full domain", async () => {
    server()
    page()
    await fill({ email: 'newcomer@example' })
    await submit()
    expect(screen.getByText('Email does not appear to be valid')).toBeInTheDocument()
    expect(signups()).toHaveLength(0)
  })

  it.each([
    ['username_taken', 'That username is already taken', 'Username is already taken'],
    ['ip_blacklisted', 'Sign up rejected. Please contact support.', 'Sign up rejected. Please contact support.'],
    ['recaptcha_failed', 'Could not verify reCAPTCHA. Please try again.', 'Could not verify you are human. Please try again.'],
    ['recaptcha_score', 'Sign up rejected due to spam detection', 'Sign up rejected due to spam detection.'],
    ['creation_failed', 'Account creation failed. Please try again.', 'Account creation failed. Please try again.'],
  ])('says why the server refused: %s', async (error, message, shown) => {
    server([refusal(error, message)])
    page()
    await fill()
    await submit()
    expect(signups()).toHaveLength(1)
    expect(screen.getByText(shown)).toBeInTheDocument()
    expect(screen.queryByText(/Welcome to Everything2/)).toBeNull()
    expect(screen.getByLabelText(/^email address/i)).toHaveValue(newcomer.email)
  })

  it('says which rule a name breaks when only sign up objects', async () => {
    server([refusal('invalid_username', 'Not that one', { problem: 'some_new_rule' })])
    page()
    await fill()
    await submit()
    expect(screen.getByText('Not that one')).toBeInTheDocument()
    expect(button()).toBeDisabled()
  })

  it("can still sign up when the name couldn't be checked", async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {})
    global.fetch = jest.fn((url) => url.startsWith('/api/user/available/') ? Promise.reject(new Error('offline')) : reply(created))
    page()
    await fill()
    expect(screen.getByText(/Couldn't check this name just now/)).toBeInTheDocument()
    await submit()
    expect(signups()).toHaveLength(1)
  })

  it("gives the server's reason for turning an address down", async () => {
    server([refusal('invalid_email', 'Email addresses can be at most 254 characters')])
    page()
    await fill()
    await submit()
    expect(screen.getByText('Email addresses can be at most 254 characters')).toBeInTheDocument()
  })

  it('reports a network failure and can try again', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {})
    server([new Error('offline'), created])
    page()
    await fill()
    await submit()
    expect(screen.getByText('Network error. Please check your connection and try again.')).toBeInTheDocument()
    expect(button()).toBeEnabled()
    await submit()
    expect(signups()).toHaveLength(2)
    expect(screen.getByText(/Welcome to Everything2/)).toBeInTheDocument()
  })

  describe('with reCAPTCHA', () => {
    const recaptcha = { use_recaptcha: 1, recaptcha_v3_public_key: 'fake-site-key' }
    const fake = (execute) => ({ enterprise: { ready: (cb) => cb(), execute } })
    const script = () => document.head.querySelector('script[src*="recaptcha"]')

    it('sends a new token with each attempt', async () => {
      const execute = jest.fn().mockResolvedValueOnce('fake-token-1').mockResolvedValueOnce('fake-token-2')
      window.grecaptcha = fake(execute)
      server([refusal('recaptcha_failed', 'Could not verify reCAPTCHA. Please try again.'), created])
      page(recaptcha)
      await fill()
      await submit()
      await submit()
      expect(execute.mock.calls).toEqual([
        ['fake-site-key', { action: 'signup' }], // the server insists on this action
        ['fake-site-key', { action: 'signup' }],
      ])
      expect(signups().map(([, o]) => JSON.parse(o.body).recaptcha_token)).toEqual(['fake-token-1', 'fake-token-2'])
      expect(screen.getByText(/Welcome to Everything2/)).toBeInTheDocument()
    })

    it('waits for the script before the form can be sent', async () => {
      server()
      page(recaptcha)
      await fill()
      expect(script().src).toBe('https://www.google.com/recaptcha/enterprise.js?render=fake-site-key')
      expect(button()).toBeDisabled()
      window.grecaptcha = fake(jest.fn())
      fireEvent.load(script())
      expect(button()).toBeEnabled()
    })

    it('says what to do when the script is blocked', async () => {
      jest.spyOn(console, 'error').mockImplementation(() => {})
      server()
      page(recaptcha)
      await fill()
      fireEvent.error(script())
      await submit()
      expect(signups()).toHaveLength(0)
      expect(screen.getByText(/allow google.com and gstatic.com here, then reload/)).toBeInTheDocument()
    })

    it("sends nothing when there's no token, and can try again", async () => {
      jest.spyOn(console, 'error').mockImplementation(() => {})
      window.grecaptcha = fake(jest.fn().mockRejectedValueOnce(new Error('no token')).mockResolvedValueOnce('fake-token'))
      server([created])
      page(recaptcha)
      await fill()
      await submit()
      expect(signups()).toHaveLength(0)
      expect(screen.getByText(/Please check your connection and try again/)).toBeInTheDocument()
      await submit()
      expect(signups()).toHaveLength(1)
    })
  })
})
