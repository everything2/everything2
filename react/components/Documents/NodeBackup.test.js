import React from 'react'
import { screen, fireEvent } from '@testing-library/react'
import NodeBackup from './NodeBackup'
import { showPage } from '../../test-utils'

describe('NodeBackup creating a backup', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const url = 'https://s3-us-west-2.amazonaws.com/nodebackup.everything2.com/me.text-html.abc.2026-12-22.zip'
  const made = { success: 1, downloadUrl: url, filename: 'me.text-html.abc.2026-12-22.zip', nodeCount: 4 }
  let post
  const show = (user = { admin: false }, available = 1) =>
    showPage(<NodeBackup user={user} />, '/api/nodebackup', { success: 1, available }, (...sent) => post(...sent))
  const create = () => fireEvent.click(screen.getByRole('button', { name: 'Create Backup' }))
  const sent = () => JSON.parse(post.mock.calls[0][1].body)

  beforeEach(() => { post = jest.fn().mockResolvedValue(reply(made)) })
  afterEach(() => { delete global.fetch })

  it('offers no form in development, where there is nowhere to store one', async () => {
    await show({ admin: true }, 0)
    expect(screen.getByText('Node backup is not available in the development environment.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('asks for everything by default and shows the download link', async () => {
    await show()
    create()
    expect(await screen.findByRole('link', { name: url })).toHaveAttribute('href', url)
    expect(post).toHaveBeenCalledTimes(1)
    expect(post.mock.calls[0][0]).toBe('/api/nodebackup/create')
    expect(post.mock.calls[0][1].method).toBe('POST')
    expect(sent()).toEqual({ contentType: 'both', format: 'both' })
    expect(screen.queryByRole('button', { name: 'Create Backup' })).toBeNull()
  })

  it.each([
    ['writeups', /plain text/, { contentType: 'writeups', format: 'raw' }],
    ['drafts', /HTML/, { contentType: 'drafts', format: 'html' }]
  ])('sends the choices made: %s', async (what, format, body) => {
    await show()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: what } })
    fireEvent.click(screen.getByRole('radio', { name: format }))
    create()
    await screen.findByText('Your backup is ready!')
    expect(sent()).toEqual(body)
  })

  it("lets an admin back up another noder and passes on the server's warning", async () => {
    const warning = "This backup contains another user's content and may include private drafts."
    post.mockResolvedValue(reply({ ...made, warning }))
    await show({ admin: true })
    fireEvent.change(screen.getByPlaceholderText('Leave blank for your own backup'), { target: { value: ' alice ' } })
    create()
    expect(await screen.findByText(warning)).toBeInTheDocument()
    expect(sent()).toEqual({ contentType: 'both', format: 'both', forNoder: 'alice' })
  })

  it("leaves the noder out when an admin doesn't name one", async () => {
    await show({ admin: true })
    fireEvent.change(screen.getByPlaceholderText('Leave blank for your own backup'), { target: { value: '  ' } })
    create()
    await screen.findByText('Your backup is ready!')
    expect(sent()).toEqual({ contentType: 'both', format: 'both' })
  })

  it('goes back to the form for another one', async () => {
    await show()
    create()
    fireEvent.click(await screen.findByRole('button', { name: 'Create Another Backup' }))
    expect(screen.getByRole('button', { name: 'Create Backup' })).toBeEnabled()
    expect(screen.queryByRole('link', { name: url })).toBeNull()
  })

  it('takes no second press while the backup is being made', async () => {
    let answer
    post.mockImplementation(() => new Promise((resolve) => { answer = resolve }))
    await show()
    create()
    expect(screen.getByRole('button', { name: 'Creating backup...' })).toBeDisabled()
    answer(reply(made))
    expect(await screen.findByText('Your backup is ready!')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'No content found to back up' })), 'No content found to back up'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to server']
  ])('shows %s, and trying again works', async (_, answer, text) => {
    post.mockImplementationOnce(answer)
    await show()
    create()
    expect(await screen.findByText(text)).toBeInTheDocument()
    create()
    expect(await screen.findByRole('link', { name: url })).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
  it('asks only an admin whose to make', async () => {
    await show({ admin: false })
    expect(screen.queryByText('(admin only)', { exact: false })).toBeNull()
  })

  it('shows why the page is not for them', async () => {
    await showPage(<NodeBackup />, '/api/nodebackup', { success: 0, error: 'Login required' })
    expect(screen.getByText('Login required')).toHaveClass('error-message')
  })
})
