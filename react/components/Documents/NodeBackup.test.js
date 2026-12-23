import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import NodeBackup from './NodeBackup'
import fixture from '../../__fixtures__/pagestate/node_backup.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('NodeBackup (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<NodeBackup data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<NodeBackup data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
  // Role-gating: the "For noder (admin only)" field renders only for user.admin.
  // The form (and thus the field) only renders when not in the dev environment.
  const prodData = { ...fixture.contentData, isDevelopment: false }
  it('shows the admin-only "For noder" field for admins (user.admin)', () => {
    const { container } = render(<NodeBackup data={prodData} user={{ admin: true }} />)
    expect(container.textContent).toContain('(admin only)')
  })
  it('hides the admin-only "For noder" field for non-admins', () => {
    const { container } = render(<NodeBackup data={prodData} user={{ admin: false }} />)
    expect(container.textContent).not.toContain('(admin only)')
  })
  it('does not crash when user is undefined', () => {
    const { container } = render(<NodeBackup data={prodData} user={undefined} />)
    expect(container.textContent).not.toContain('(admin only)')
  })
})

describe('NodeBackup creating a backup', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const url = 'https://s3-us-west-2.amazonaws.com/nodebackup.everything2.com/me.text-html.abc.2026-12-22.zip'
  const made = { success: 1, downloadUrl: url, filename: 'me.text-html.abc.2026-12-22.zip', nodeCount: 4 }
  const show = (user = { admin: false }, isDevelopment = false) =>
    render(<NodeBackup data={{ type: 'node_backup', isDevelopment }} user={user} />)
  const create = () => fireEvent.click(screen.getByRole('button', { name: 'Create Backup' }))
  const sent = () => JSON.parse(global.fetch.mock.calls[0][1].body)

  beforeEach(() => { global.fetch = jest.fn().mockResolvedValue(reply(made)) })
  afterEach(() => { delete global.fetch })

  it('offers no form in development, where there is nowhere to store one', () => {
    show({ admin: true }, true)
    expect(screen.getByText('Node backup is not available in the development environment.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('asks for everything by default and shows the download link', async () => {
    show()
    create()
    expect(await screen.findByRole('link', { name: url })).toHaveAttribute('href', url)
    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/nodebackup/create')
    expect(global.fetch.mock.calls[0][1].method).toBe('POST')
    expect(sent()).toEqual({ contentType: 'both', format: 'both' })
    expect(screen.queryByRole('button', { name: 'Create Backup' })).toBeNull()
  })

  it.each([
    ['writeups', /plain text/, { contentType: 'writeups', format: 'raw' }],
    ['drafts', /HTML/, { contentType: 'drafts', format: 'html' }]
  ])('sends the choices made: %s', async (what, format, body) => {
    show()
    fireEvent.change(screen.getByRole('combobox'), { target: { value: what } })
    fireEvent.click(screen.getByRole('radio', { name: format }))
    create()
    await screen.findByText('Your backup is ready!')
    expect(sent()).toEqual(body)
  })

  it("lets an admin back up another noder and passes on the server's warning", async () => {
    const warning = "This backup contains another user's content and may include private drafts."
    global.fetch.mockResolvedValue(reply({ ...made, warning }))
    show({ admin: true })
    fireEvent.change(screen.getByPlaceholderText('Leave blank for your own backup'), { target: { value: ' alice ' } })
    create()
    expect(await screen.findByText(warning)).toBeInTheDocument()
    expect(sent()).toEqual({ contentType: 'both', format: 'both', forNoder: 'alice' })
  })

  it("leaves the noder out when an admin doesn't name one", async () => {
    show({ admin: true })
    fireEvent.change(screen.getByPlaceholderText('Leave blank for your own backup'), { target: { value: '  ' } })
    create()
    await screen.findByText('Your backup is ready!')
    expect(sent()).toEqual({ contentType: 'both', format: 'both' })
  })

  it('goes back to the form for another one', async () => {
    show()
    create()
    fireEvent.click(await screen.findByRole('button', { name: 'Create Another Backup' }))
    expect(screen.getByRole('button', { name: 'Create Backup' })).toBeEnabled()
    expect(screen.queryByRole('link', { name: url })).toBeNull()
  })

  it('takes no second press while the backup is being made', async () => {
    let answer
    global.fetch.mockImplementation(() => new Promise((resolve) => { answer = resolve }))
    show()
    create()
    expect(screen.getByRole('button', { name: 'Creating backup...' })).toBeDisabled()
    answer(reply(made))
    expect(await screen.findByText('Your backup is ready!')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'No content found to back up' })), 'No content found to back up'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to server']
  ])('shows %s, and trying again works', async (_, answer, text) => {
    global.fetch.mockImplementationOnce(answer)
    show()
    create()
    expect(await screen.findByText(text)).toBeInTheDocument()
    create()
    expect(await screen.findByRole('link', { name: url })).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
})
