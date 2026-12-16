import React from 'react'
import { render, screen } from '@testing-library/react'
import Login from './Login'
import fixture from '../../__fixtures__/pagestate/login.json'

jest.mock('../LoginForm', () => (props) => <div data-testid="login-form" data-redirect={props.redirectTo} />)

// react/test-setup.js replaces window.location with a plain object.
const setSearch = (search) => {
  window.location.search = search
}

describe('Login', () => {
  afterEach(() => setSearch(''))

  it('mounts against the captured pagestate payload', () => {
    const { container } = render(<Login data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })

  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })

  it('a guest gets the form, which goes to the front page afterwards', () => {
    render(<Login data={{ type: 'login' }} user={{ guest: true }} />)
    expect(screen.getByText(/Welcome to Everything2/)).toBeInTheDocument()
    expect(screen.getByTestId('login-form')).toHaveAttribute('data-redirect', '/')
  })

  it('with ?return=, the form brings them back to that page (#4895)', () => {
    setSearch('?return=%2Ftitle%2FMessage%2520Inbox')
    render(<Login data={{ type: 'login' }} user={{ guest: true }} />)
    expect(screen.getByText('Sign in to see that page.')).toBeInTheDocument()
    expect(screen.getByTestId('login-form')).toHaveAttribute('data-redirect', '/title/Message%20Inbox')
  })

  it('ignores a ?return= that leaves the site', () => {
    setSearch('?return=%2F%2Fexample.com')
    render(<Login data={{ type: 'login' }} user={{ guest: true }} />)
    expect(screen.getByTestId('login-form')).toHaveAttribute('data-redirect', '/')
  })

  it('a signed-in member is told so, with a link on to the page they were opening', () => {
    setSearch('?return=%2Ftitle%2FDrafts')
    render(<Login data={{ type: 'login' }} user={{ node_id: 5, title: 'alice', guest: false }} />)
    expect(screen.getByText(/already signed in as/)).toBeInTheDocument()
    expect(screen.queryByTestId('login-form')).toBeNull()
    expect(screen.getByRole('link', { name: /Continue to the page/ })).toHaveAttribute('href', '/title/Drafts')
  })
})
