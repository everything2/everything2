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
