import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Settings, { SettingsForm } from './Settings'
import { mockPage, showPage } from '../../test-utils'

const answer = { success: 1, settingsPreferences: {}, advancedPreferences: {}, availableStylesheets: [], profileData: {} }

describe('Settings loading', () => {
  afterEach(() => { delete global.fetch })
  const viewer = { node_id: 5, title: 'me', editor: false }

  it('waits for the settings, then shows them', async () => {
    mockPage('/api/settings', { ...answer, settingsPreferences: { votesafety: 1 } })
    render(<Settings data={{ type: 'settings' }} user={viewer} />)
    expect(screen.getByText('Loading...')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /save changes/i })).toBeNull()
    expect(await screen.findByRole('checkbox', { name: /confirmation when voting/i })).toBeChecked()
  })

  it('shows why not', async () => {
    await showPage(<Settings data={{ type: 'settings' }} />, '/api/settings', { success: 0, error: 'Login required' })
    expect(screen.getByText('Login required')).toHaveClass('error-message')
  })

  it('opens Admin Settings on the Admin tab for an editor, and on the first tab for anyone else', async () => {
    const page = (editor) => showPage(<Settings data={{ type: 'settings', defaultTab: 'admin' }} user={{ ...viewer, editor }} />,
      '/api/settings', { ...answer, editorPreferences: { hidenodenotes: 0 }, macros: [] })
    const { unmount } = await page(true)
    expect(screen.queryByText('Look and Feel')).toBeNull()
    expect(screen.getByText(/each macro is limited to/i)).toBeInTheDocument()
    unmount()
    await page(false)
    expect(screen.getByText('Look and Feel')).toBeInTheDocument()
  })

  it('names the theme they chose', async () => {
    await showPage(<Settings data={{ defaultTab: 'advanced' }} user={viewer} />, '/api/settings', { ...answer, settingsPreferences: { userstyle: '12' }, availableStylesheets: [{ node_id: 12, title: 'Jukka' }, { node_id: 13, title: 'Other' }] })
    expect(screen.getByText(/^Current:/)).toHaveTextContent('Current: Jukka')
  })

  it('lists their bookmarks, and drops the ones they remove once saved', async () => {
    const post = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1 }) })
    await showPage(<Settings data={{ defaultTab: 'profile' }} user={viewer} />, '/api/settings', { ...answer, bookmarks: [{ node_id: 1, title: 'tea' }, { node_id: 2, title: 'coffee' }] }, post)
    fireEvent.click(screen.getByRole('checkbox', { name: 'coffee' }))
    fireEvent.click(screen.getByRole('button', { name: /save changes/i }))
    await waitFor(() => expect(screen.queryByText('coffee')).toBeNull())
    expect(screen.getByRole('checkbox', { name: 'tea' })).not.toBeChecked()
    expect(JSON.parse(post.mock.calls[0][1].body)).toMatchObject({ node_id: 5, bookmark_remove: [2] })
  })
})
// #4390 contentData global dedup: the isEditor role flag is read from the global
// e2.user prop (user.editor) rather than a duplicated contentData key.
describe('Settings editor gating via user prop (#4390)', () => {
  const data = answer

  it('shows the Admin tab when user.editor is true', () => {
    const { container } = render(
      <SettingsForm data={data} user={{ editor: true }} />
    )
    expect(container.textContent).toMatch(/admin/i)
  })
  it('hides the Admin tab when user.editor is false', () => {
    const { container } = render(
      <SettingsForm data={data} user={{ editor: false }} />
    )
    expect(container.textContent).not.toMatch(/admin/i)
  })
  it('does not crash when user is undefined', () => {
    const { container } = render(
      <SettingsForm data={data} user={undefined} />
    )
    expect(container.textContent).not.toMatch(/admin/i)
  })
})

// #4399 contentData identity dedup: the viewer's own identity (node_id/title) is read
// from the global e2.user prop, NOT from a duplicated data.currentUser key. The Perl
// page no longer emits currentUser, so a stale data.currentUser must be ignored.
describe('Settings viewer identity via user prop (#4399)', () => {
  const data = answer

  it('renders the viewer username from the user prop', () => {
    const { container } = render(
      <SettingsForm data={data} user={{ node_id: 12345, title: 'viewerself' }} />
    )
    // SettingsNavigation only renders the View Profile link when a username is present,
    // and links to /user/<username> built from the viewer's own title.
    const profileLink = container.querySelector('a[href="/user/viewerself"]')
    expect(profileLink).not.toBeNull()
    expect(profileLink.textContent).toMatch(/view profile/i)
  })

  it('does not render a profile link when there is no viewer identity', () => {
    const { container } = render(
      <SettingsForm data={data} user={undefined} />
    )
    expect(container.querySelector('a[href^="/user/"]')).toBeNull()
  })
})

// user.email used to hold 40 characters and prod cut longer addresses off (#4914)
describe('Settings profile field limits', () => {
  it('takes an email address up to 254 characters and a real name up to 40', () => {
    const data = answer
    const { container } = render(<SettingsForm data={data} defaultTab="profile" user={{}} />)
    expect(container.querySelector('input[name="email"]').getAttribute('maxlength')).toBe('254')
    expect(container.querySelector('input[name="realname"]').getAttribute('maxlength')).toBe('40')
  })
})

// A new email address is confirmed from that address before it's stored (#4908)
describe('Settings email confirmation', () => {
  const profile = (extra) => ({
    ...answer,
    profileData: { email: 'old@example.com', ...extra }
  })
  const user = { node_id: 12345, title: 'viewerself' }
  const origLocation = window.location
  // The test environment's location is fixed, so arrive on the link by overriding it
  const arriveWith = (search) => {
    Object.defineProperty(window, 'location', {
      value: { ...origLocation, pathname: '/title/Settings', search, hash: '#profile' },
      writable: true,
      configurable: true
    })
  }
  let replaceState
  beforeEach(() => { replaceState = jest.spyOn(window.history, 'replaceState').mockImplementation(() => {}) })
  afterEach(() => {
    delete global.fetch
    replaceState.mockRestore()
    Object.defineProperty(window, 'location', { value: origLocation, writable: true, configurable: true })
  })

  it('shows a change waiting for confirmation', () => {
    render(<SettingsForm data={profile({ pending_email: 'new@example.org' })} defaultTab="profile" user={user} />)
    expect(screen.getByText(/we sent a link to/)).toHaveTextContent('new@example.org')
  })

  it('follows the link: confirms the token, shows the new address, and drops the token from the address bar', async () => {
    arriveWith('?confirm_email=abc123')
    global.fetch = jest.fn().mockResolvedValue({ json: async () => ({ success: 1, state: 'confirmed', email: 'new@example.org' }) })
    render(<SettingsForm data={profile({ pending_email: 'new@example.org' })} defaultTab="profile" user={user} />)
    expect(await screen.findByText('Your email address is now new@example.org.')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/user/confirm_email')
    expect(JSON.parse(opts.body)).toEqual({ token: 'abc123' })
    expect(replaceState).toHaveBeenCalledWith({}, '', '/title/Settings#profile')
    expect(screen.getByText('Currently: new@example.org')).toBeInTheDocument()
    expect(screen.queryByText(/we sent a link to/)).toBeNull()
  })

  it('says why a link did not work', async () => {
    arriveWith('?confirm_email=stale')
    global.fetch = jest.fn().mockResolvedValue({ json: async () => ({ success: 0, state: 'expired', error: 'That confirmation link has expired.' }) })
    render(<SettingsForm data={profile({ pending_email: 'new@example.org' })} defaultTab="profile" user={user} />)
    expect(await screen.findByText('That confirmation link has expired.')).toBeInTheDocument()
    expect(screen.getByText('Currently: old@example.com')).toBeInTheDocument()
  })

  it('does nothing without a link', () => {
    global.fetch = jest.fn()
    render(<SettingsForm data={profile({})} defaultTab="profile" user={user} />)
    expect(global.fetch).not.toHaveBeenCalled()
    expect(replaceState).not.toHaveBeenCalled()
  })
})
