import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import DrNatesSecretLab from './DrNatesSecretLab'
describe('DrNatesSecretLab', () => {
  afterEach(() => { delete global.fetch; openAt() })

  it('refuses anyone but admins, resurrecting nothing', () => {
    openAt('?olde2nodeid=77')
    const fetch = mockApi()
    render(<DrNatesSecretLab user={{ editor: true }} />)
    expect(screen.getByText('This page is restricted to administrators.')).toBeInTheDocument()
    expect(fetch).not.toHaveBeenCalled()
  })

  it.each([['?olde2nodeid=77', 'tomb'], ['?olde2nodeid=77&heaven=1', 'heaven']])(
    'fills in the form from the RESURRECT link (%s), and waits for the button', async (search, source) => {
      openAt(search)
      const fetch = mockApi({ '/api/resurrect/node': { success: 0, error: 'Not in there' } })
      render(<DrNatesSecretLab user={{ admin: true }} />)
      expect(screen.getByLabelText('Node ID to resurrect:').value).toBe('77')
      expect(fetch).not.toHaveBeenCalled()

      fireEvent.click(screen.getByRole('button', { name: 'Resurrect Node' }))
      expect(await screen.findByText(/Not in there/)).toBeInTheDocument()
      expect(JSON.parse(fetch.mock.calls[0][1].body)).toMatchObject({ node_id: 77, source })
    })

  it('starts empty otherwise, leaving the title to the page header (#4743)', () => {
    const fetch = mockApi()
    const { container } = render(<DrNatesSecretLab user={{ admin: true }} />)
    expect(screen.getByLabelText('Node ID to resurrect:').value).toBe('')
    expect(container.querySelector('h1')).toBeNull()
    expect(fetch).not.toHaveBeenCalled()
  })
})

describe('DrNatesSecretLab resurrecting', () => {
  const resurrect = async (reply) => {
    global.fetch = jest.fn().mockResolvedValue({ json: () => Promise.resolve(reply) })
    render(<DrNatesSecretLab user={{ admin: true }} />)
    fireEvent.change(screen.getByLabelText('Node ID to resurrect:'), { target: { value: '123' } })
    fireEvent.click(screen.getByRole('button', { name: 'Resurrect Node' }))
    await waitFor(() => expect(screen.getByText('Success!')).toBeTruthy())
  }
  afterEach(() => { delete global.fetch })

  it('tells the admin a resurrected account needs a password reset', async () => {
    await resurrect({ success: 1, message: 'Node 123 successfully resurrected from tomb', node_id: 123,
      title: 'someone', passwordResetNeeded: true, e2nodeAttached: false })
    expect(screen.getByText(/The account has no password/)).toBeTruthy()
    expect(screen.getByRole('link', { name: 'Reset password' }).getAttribute('href')).toBe('/title/Reset%20password')
  })

  it('says nothing about passwords for other nodes', async () => {
    await resurrect({ success: 1, message: 'Node 123 successfully resurrected from tomb', node_id: 123,
      title: 'a draft', passwordResetNeeded: false, e2nodeAttached: false })
    expect(screen.queryByText(/The account has no password/)).toBeNull()
  })
})
