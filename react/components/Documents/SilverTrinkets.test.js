import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import SilverTrinkets from './SilverTrinkets'
import fixture from '../../__fixtures__/pagestate/silver_trinkets.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('SilverTrinkets (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SilverTrinkets data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SilverTrinkets data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page gets the shared user object, which says `admin`, not `is_admin` (#4874)
describe('SilverTrinkets admin lookup', () => {
  it('is shown to admins', () => {
    render(<SilverTrinkets data={fixture.contentData} e2={fixture} user={{ node_id: 1, title: 'root', admin: true }} />)
    expect(screen.getByText('Admin Lookup')).toBeInTheDocument()
  })
  it('is not shown to members', () => {
    render(<SilverTrinkets data={fixture.contentData} e2={fixture} user={{ node_id: 2, title: 'member', admin: false }} />)
    expect(screen.queryByText('Admin Lookup')).toBeNull()
  })
})

// The lookup API answers errors as HTTP 200 with success: 0 (the API convention)
describe('SilverTrinkets admin lookup submit', () => {
  const admin = { node_id: 1, title: 'root', admin: true }
  afterEach(() => { delete global.fetch })

  const submit = (name) => {
    render(<SilverTrinkets data={fixture.contentData} e2={fixture} user={admin} />)
    fireEvent.change(screen.getByPlaceholderText('Enter username'), { target: { value: name } })
    fireEvent.click(screen.getByRole('button', { name: 'Lookup' }))
  }

  it('shows the looked-up sanctity', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, username: 'genericeditor', sanctity: 7 }),
    })
    submit('genericeditor')
    await waitFor(() => expect(screen.getByText(/'s sanctity: 7/)).toBeInTheDocument())
    expect(global.fetch.mock.calls[0][0]).toBe('/api/user/sanctity?username=genericeditor')
  })

  it('shows the error from a success: 0 answer', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {})
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 0, error: "User 'nobody' not found" }),
    })
    submit('nobody')
    await waitFor(() => expect(screen.getByText("User 'nobody' not found")).toBeInTheDocument())
    expect(screen.queryByText(/'s sanctity:/)).toBeNull()
    console.error.mockRestore()
  })
})
