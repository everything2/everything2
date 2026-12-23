import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import UserDisplay from './UserDisplay'

// Mock child components that pull in network/state we don't care about for
// date-rendering tests.
jest.mock('../LinkNode', () => function MockLinkNode({ title, display }) {
  return <span>{display || title}</span>
})
jest.mock('../MessageBox', () => function MockMessageBox() { return null })
jest.mock('../UserToolsModal', () => function MockUserToolsModal() { return null })
jest.mock('../TimeSince', () => function MockTimeSince() { return null })
jest.mock('../Editor/E2HtmlSanitizer', () => ({
  renderE2Content: (text) => ({ html: text || '' }),
}))

const baseProps = {
  e2: { user: { guest: false, title: 'viewer' } },
  data: {
    user: {
      node_id: 1,
      title: 'Oolong',
      createtime: '2001-04-14T23:28:51Z', // The actual production timestamp from the bug
      lasttime: '2026-05-10T16:02:27Z',
      categories: [],
      groups: [],
      doctext: '',
    },
    viewer: { is_editor: false },
    is_own: false,
    is_ignored: 0,
    is_infected: false,
    message_count: 0,
    recent_writeup_count: 0,
  },
}

describe('UserDisplay date formatting (issue #4056)', () => {
  it('renders user createtime as the UTC calendar date, not the viewer\'s local-TZ date', () => {
    render(<UserDisplay {...baseProps} />)
    // 2001-04-14T23:28:51Z is April 14 in UTC. Pre-fix, viewers east of UTC
    // saw "April 15" because toLocaleDateString defaulted to local TZ.
    expect(screen.getByText(/April 14, 2001/)).toBeInTheDocument()
  })

  it('renders lasttime in UTC as well', () => {
    render(<UserDisplay {...baseProps} />)
    // 2026-05-10T16:02:27Z is May 10 in UTC.
    expect(screen.getByText(/May 10, 2026/)).toBeInTheDocument()
  })

  it('handles edge-of-day UTC timestamps consistently for all viewers', () => {
    // 23:59:00 UTC on April 14: viewers anywhere from UTC-23 to UTC+0 would
    // see April 14 as their local day, but anyone east of UTC would see
    // April 15 with the old behavior. With timeZone:'UTC' it's always April 14.
    const edgeProps = {
      ...baseProps,
      data: {
        ...baseProps.data,
        user: { ...baseProps.data.user, createtime: '2001-04-14T23:59:00Z' },
      },
    }
    render(<UserDisplay {...edgeProps} />)
    expect(screen.getByText(/April 14, 2001/)).toBeInTheDocument()
  })

  it('renders "forever" for null createtime', () => {
    const noDateProps = {
      ...baseProps,
      data: {
        ...baseProps.data,
        user: { ...baseProps.data.user, createtime: null, lasttime: null },
      },
    }
    render(<UserDisplay {...noDateProps} />)
    // formatDate(null) returns <em>forever</em>
    const forevers = screen.getAllByText('forever')
    expect(forevers.length).toBeGreaterThan(0)
    expect(forevers[0].tagName).toBe('EM')
  })

  it('renders "forever" for epoch 0 / invalid date', () => {
    const epochProps = {
      ...baseProps,
      data: {
        ...baseProps.data,
        user: {
          ...baseProps.data.user,
          createtime: '1970-01-01T00:00:00Z',
          lasttime: 'not a date',
        },
      },
    }
    render(<UserDisplay {...epochProps} />)
    const forevers = screen.getAllByText('forever')
    expect(forevers.length).toBeGreaterThan(0)
  })
})

// Regression coverage for the React-vs-Perl truthy bug pattern: viewer
// flags arrive from the server as 0/1 numbers, not JS booleans. A bare
// `{viewer.is_admin && <X/>}` renders the literal "0" when is_admin is 0.
// Coerce with `!!(...)`.
describe('UserDisplay viewer-flag truthy handling', () => {
  const numericViewerProps = {
    ...baseProps,
    data: {
      ...baseProps.data,
      // Match what the Perl serializer actually sends: ints, not booleans.
      viewer: { is_editor: 0, is_chanop: 0, is_admin: 0, is_guest: 0 },
    },
  }

  it('does not render a literal "0" in the icon row when viewer has no roles', () => {
    const { container } = render(<UserDisplay {...numericViewerProps} />)
    const iconRow = container.querySelector('.user-display__icon-row')
    // The bug: `{(is_editor || is_chanop || is_admin) && <button/>}` returned
    // 0 (number) and React rendered it as the text node "0" next to the star.
    if (iconRow) {
      // Allow whitespace-only; reject any literal "0" text content.
      expect(iconRow.textContent.replace(/\s+/g, '')).not.toBe('0')
      // Stronger: no direct-child text node should be "0".
      const stray = [...iconRow.childNodes].some(
        (n) => n.nodeType === Node.TEXT_NODE && n.textContent.trim() === '0'
      )
      expect(stray).toBe(false)
    }
  })

  it('does not render a literal "0" in the body when viewer is not an editor and user is locked', () => {
    const lockedUserProps = {
      ...numericViewerProps,
      data: {
        ...numericViewerProps.data,
        user: {
          ...numericViewerProps.data.user,
          acctlock: { node_id: 999, title: 'someadmin' },
        },
      },
    }
    const { container } = render(<UserDisplay {...lockedUserProps} />)
    // Same pattern: `{user.acctlock && viewer.is_editor && <p/>}` rendered "0".
    // The acctlock paragraph correctly stays hidden for non-editors AND no
    // stray "0" gets injected.
    expect(screen.queryByText(/Account locked/)).not.toBeInTheDocument()
    const allText = container.textContent
    // Crude but effective: no isolated "0" appearing between elements
    expect(allText).not.toMatch(/(^|[>\s])0([<\s]|$)/)
  })
})

describe('UserDisplay daily votes and C!s (#4659)', () => {
  it('shows your daily votes and C!s when the server sends them (own homenode)', () => {
    const props = {
      ...baseProps,
      data: { ...baseProps.data, is_own: 1, daily_votes_and_cools: { votes_left: 7, votes: 25, cools_left: 2, cools: 3 } },
    }
    const { container } = render(<UserDisplay {...props} />)
    expect(screen.getByText('your daily votes and C!s')).toBeInTheDocument()
    const row = container.querySelector('.user-display__daily-votes')
    expect(row.textContent.replace(/\s+/g, ' ')).toMatch(/7 \/ 25 votes \| 2 \/ 3 C!s/)
  })

  it('shows nothing when the server leaves them out (someone else, or hidevotedata)', () => {
    render(<UserDisplay {...baseProps} />)
    expect(screen.queryByText('your daily votes and C!s')).not.toBeInTheDocument()
  })
})

// The star posts to /api/favorites, the cure to /api/user/cure (#4779)
describe('UserDisplay actions', () => {
  const roles = { is_guest: 0, is_editor: 0, is_chanop: 0, is_admin: 0 }
  const page = ({ viewer, ...o } = {}) => render(
    <UserDisplay {...baseProps} data={{ ...baseProps.data, is_own: 0, is_infected: 0, is_favorited: 0, ...o, viewer: { ...roles, ...viewer } }} />
  )
  const reply = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
  const button = (name) => screen.getByRole('button', { name })
  const click = (name) => act(async () => { fireEvent.click(button(name)) })
  const cutOff = () => Promise.reject(new Error('offline'))

  beforeEach(() => { jest.spyOn(console, 'error').mockImplementation(() => {}) })
  afterEach(() => { jest.restoreAllMocks(); delete global.fetch })

  describe('favorite', () => {
    const favorited = (is_favorited) => reply({ success: 1, node_id: 1, title: 'Oolong', is_favorited })
    const requests = () => global.fetch.mock.calls.map(([url, o]) => [o.method, url])

    it('favorites, then unfavorites', async () => {
      global.fetch = jest.fn().mockReturnValueOnce(favorited(1)).mockReturnValueOnce(favorited(0))
      page()
      expect(button('Favorite')).toHaveAttribute('title', "Get notifications for Oolong's writeups")
      await click('Favorite')
      expect(button('Favorited')).toHaveAttribute('title', "Stop notifications for Oolong's writeups")
      await click('Favorited')
      expect(button('Favorite')).toBeInTheDocument()
      expect(requests()).toEqual([
        ['POST', '/api/favorites/1/action/favorite'],
        ['POST', '/api/favorites/1/action/unfavorite'],
      ])
    })

    it('starts from what the server says', async () => {
      global.fetch = jest.fn(() => favorited(0))
      page({ is_favorited: 1 })
      await click('Favorited')
      expect(requests()).toEqual([['POST', '/api/favorites/1/action/unfavorite']])
    })

    it.each([
      ['refused', () => reply({ success: 0, error: 'User not found' }), 'User not found'],
      ['cut off', cutOff, 'Network error while changing your favorites'],
    ])("doesn't light the star when the request is %s, says why, and can try again", async (_, failure, text) => {
      global.fetch = jest.fn().mockImplementationOnce(failure).mockReturnValueOnce(favorited(1))
      page()
      await click('Favorite')
      expect(button('Favorite')).toBeEnabled()
      expect(screen.getByRole('alert')).toHaveTextContent(text)
      await click('Favorite')
      expect(button('Favorited')).toBeInTheDocument()
      expect(screen.queryByRole('alert')).toBeNull()
    })

    it.each([
      ['your own homenode', { is_own: 1 }],
      ['guests', { viewer: { is_guest: 1 } }],
    ])('has no star for %s', (_, o) => {
      page(o)
      expect(screen.queryByRole('button', { name: /favorite/i })).toBeNull()
    })
  })

  describe('curing an infection', () => {
    const admin = { is_editor: 1, is_admin: 1 }
    const cured = () => reply({ success: 1, message: 'Infection cured for user Oolong', username: 'Oolong' })

    it('sends the user and takes the warning down', async () => {
      global.fetch = jest.fn(cured)
      page({ is_infected: 1, viewer: admin })
      expect(screen.getByText('infected')).toBeInTheDocument()
      await click('Cure Infection')
      expect(global.fetch).toHaveBeenCalledTimes(1)
      const [url, options] = global.fetch.mock.calls[0]
      expect(url).toBe('/api/user/cure')
      expect(options.method).toBe('POST')
      expect(JSON.parse(options.body)).toEqual({ user_id: 1 })
      expect(screen.queryByText('infected')).toBeNull()
      expect(screen.getByText('Infection cured successfully')).toBeInTheDocument()
    })

    it.each([
      ["the server's reason", () => reply({ success: 0, error: 'User is not infected' }), 'User is not infected'],
      ['a network failure', cutOff, 'Network error while curing infection'],
    ])('shows %s, keeps the warning and can try again', async (_, failure, message) => {
      global.fetch = jest.fn().mockImplementationOnce(failure).mockImplementationOnce(cured)
      page({ is_infected: 1, viewer: admin })
      await click('Cure Infection')
      expect(screen.getByText(message)).toBeInTheDocument()
      expect(screen.getByText('infected')).toBeInTheDocument()
      await click('Cure Infection')
      expect(screen.queryByText('infected')).toBeNull()
    })

    it('warns editors without offering the cure, and tells members nothing', () => {
      const { unmount } = page({ is_infected: 1, viewer: { is_editor: 1 } })
      expect(screen.getByText('infected')).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'Cure Infection' })).toBeNull()
      unmount()
      page({ is_infected: 1 })
      expect(screen.queryByText('infected')).toBeNull()
    })
  })
})
