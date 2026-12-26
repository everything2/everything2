import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import ConfirmPassword from './ConfirmPassword'

afterEach(() => { delete global.fetch; openAt() })

const LINK = '?user=alice&token=tok%2F123&action=activate&expiry=1799999999'

// The page behind an emailed link: what confirm_link says of it, and what confirm answers
const open = (search, link, confirm) => {
  openAt(search)
  const fetch = mockApi({ '/api/users/confirm_link': link, '/api/users/confirm': confirm })
  const view = render(<ConfirmPassword />)
  return {
    ...view,
    asked: () => fetch.mock.calls.map(([url]) => url),
    submitted: () => JSON.parse(fetch.mock.calls.find(([url]) => url === '/api/users/confirm')[1].body)
  }
}

describe('ConfirmPassword: what the link opens', () => {
  it('asks about the link without passing its token on, then offers the form', async () => {
    const { container, asked } = open(LINK, { success: 1, state: 'login_required' })
    expect(container.textContent).toBe('Loading...')
    expect(await screen.findByText('Please log in with your username and password to activate your account:')).toBeInTheDocument()
    expect(asked()).toEqual(['/api/users/confirm_link?user=alice&action=activate&expiry=1799999999'])
    expect(container.querySelector('input[name="user"]')).toHaveValue('alice')
    expect(screen.getByRole('button', { name: 'activate' })).toBeDisabled()
  })

  it.each(['', '?user=alice&action=activate', '?token=x&action=activate', '?user=alice&token=x'])(
    'an incomplete link (%s) gets the email guidance, asking nothing', (search) => {
      const { container, asked } = open(search)
      expect(container.textContent).toMatch(/click on or copy and paste the link from the email/i)
      expect(asked()).toEqual([])
    })

  it.each([
    ['invalid_action', {}, 'Invalid action.', null],
    ['expired', { renewLink: '/node/5' }, 'This link has expired. But you can get a new one.', '/node/5'],
    ['no_user', { signupLink: '/node/9' }, 'The account you are trying to activate does not exist. But you can create a new one.', '/node/9'],
    ['locked', {}, "We're sorry, but we don't accept new users from the IP address you used to create this account. Please get in touch with us if you think this is a mistake.", null],
  ])('%s says so', async (state, links, text, href) => {
    const { container } = open(LINK, { success: 1, state, ...links })
    await waitFor(() => expect(container.querySelector('.confirm-password__error')).not.toBeNull())
    expect(container.textContent.trim()).toBe(text)
    if (href) expect(container.querySelector('a')).toHaveAttribute('href', href)
    expect(container.querySelector('form')).toBeNull()
  })

  it('still offers the form when it cannot find out: confirm checks the link again', async () => {
    const { container } = open(LINK, undefined)
    await waitFor(() => expect(container.querySelector('form')).not.toBeNull())
    expect(container.textContent).toMatch(/Please log in with your username and password to activate/)
  })
})

// op=login retired -> POST /api/users/confirm (#4335 Phase 3)
describe('ConfirmPassword: logging in', () => {
  const ready = async (confirm, search = LINK) => {
    const page = open(search, { success: 1, state: 'login_required' }, confirm)
    await waitFor(() => expect(page.container.querySelector('form')).not.toBeNull())
    const submit = (password) => {
      const box = page.container.querySelector('input[type="password"]')
      if (password) fireEvent.change(box, { target: { value: password } })
      fireEvent.submit(box.form)
    }
    return { ...page, submit }
  }

  it('sends the link and password, and goes to the profile once activated', async () => {
    const { submit, submitted } = await ready({ success: 1, state: 'success_activate', profileUrl: '/node/42' })
    submit('hunter2')
    await waitFor(() => expect(window.location.href).toBe('/node/42'))
    expect(submitted()).toEqual({
      username: 'alice', passwd: 'hunter2', token: 'tok/123', action: 'activate', expiry: '1799999999',
    })
  })

  it('goes to the front page after a reset', async () => {
    const { submit } = await ready({ success: 1, state: 'success_reset' }, LINK.replace('activate', 'reset'))
    submit('hunter2')
    await waitFor(() => expect(window.location.href).toBe('/'))
  })

  it('sends nothing without a password', async () => {
    const { submit, asked } = await ready({})
    submit('')
    expect(asked()).toHaveLength(1)
  })

  it('stays on the form when the password or link is wrong', async () => {
    const { submit, container } = await ready({ success: 0, state: 'login_required' })
    submit('wrong')
    expect(await screen.findByText('Password or link invalid. Please try again.')).toBeInTheDocument()
    expect(container.querySelector('input[type="password"]')).toHaveValue('wrong')
  })

  it('says when the link ran out while the form was open', async () => {
    const { submit, container } = await ready({ success: 0, state: 'expired' })
    submit('hunter2')
    expect(await screen.findByText(/This link has expired/)).toBeInTheDocument()
    expect(container.querySelector('form')).toBeNull()
  })

  it('says when the request fails', async () => {
    const { submit } = await ready(undefined)
    submit('hunter2')
    expect(await screen.findByText('Something went wrong. Please try again.')).toBeInTheDocument()
  })

  it('includes expires when "stay logged in" is checked', async () => {
    const { submit, submitted, container } = await ready({ success: 1, state: 'success_reset' })
    fireEvent.click(container.querySelector('input[type="checkbox"]'))
    submit('newpw')
    await waitFor(() => expect(window.location.href).toBe('/'))
    expect(submitted().expires).toBe('+10y')
  })
})
