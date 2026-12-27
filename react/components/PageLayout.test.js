import React from 'react'
import { act, fireEvent, render, screen } from '@testing-library/react'
import PageLayout from './PageLayout'
import { useIsMobile } from '../hooks/useMediaQuery'

jest.mock('../hooks/useMediaQuery', () => ({ useIsMobile: jest.fn(() => false) }))

jest.mock('./Layout/MobileBottomNav', () => {
  return function MockMobileBottomNav({ onShowNodelets, currentRoom, otherUsersCount }) {
    return <button type="button" onClick={onShowNodelets} data-room={currentRoom} data-users={otherUsersCount}>Nodelets</button>
  }
})

// Mock DocumentComponent
jest.mock('./DocumentComponent', () => {
  return function MockDocumentComponent({ data, user, e2 }) {
    return (
      <div data-testid="document-component">
        Document: {data?.type || 'unknown'}
        {user && <span> - User: {user.title}</span>}
        {user && user.votesleft !== undefined && (
          <span data-testid="doc-votesleft">{user.votesleft}</span>
        )}
        {user && user.coolsleft !== undefined && (
          <span data-testid="doc-coolsleft">{user.coolsleft}</span>
        )}
      </div>
    )
  }
})

// Mock E2ReactRoot (sidebar) - not the focus of these tests
jest.mock('./E2ReactRoot', () => {
  return function MockE2ReactRoot({ onOtherUsersUpdate }) {
    return <div data-testid="sidebar" onDoubleClick={() => onOtherUsersUpdate({ currentRoomId: 555, userCount: 3 })}>Sidebar</div>
  }
})

// Mock Layout components
jest.mock('./Layout/Header', () => {
  return function MockHeader() {
    return <div data-testid="header">Header</div>
  }
})

jest.mock('./Layout/PageHeader', () => {
  return function MockPageHeader({ node, hideCreatedBy, children }) {
    return (
      <div data-testid="pageheader" data-hide-createdby={hideCreatedBy ? '1' : '0'}>
        <h1 data-testid="pageheader-title">{node?.title}</h1>
        {children}
      </div>
    )
  }
})

jest.mock('./Layout/GoogleAds', () => {
  const MockGoogleAds = () => null
  MockGoogleAds.FooterAd = () => null
  return MockGoogleAds
})

jest.mock('./PageActions', () => {
  return function MockPageActions() {
    return null
  }
})

describe('PageLayout', () => {
  describe('with contentData', () => {
    it('renders DocumentComponent when contentData is provided', () => {
      const e2 = {
        contentData: { type: 'e2node', title: 'Test Node' },
        user: { node_id: 123, title: 'testuser' }
      }

      render(<PageLayout e2={e2} />)

      expect(screen.getByTestId('document-component')).toBeInTheDocument()
      expect(screen.getByText(/Document: e2node/)).toBeInTheDocument()
    })

    it('passes user to DocumentComponent', () => {
      const e2 = {
        contentData: { type: 'writeup' },
        user: { node_id: 123, title: 'testuser' }
      }

      render(<PageLayout e2={e2} />)

      expect(screen.getByText(/User: testuser/)).toBeInTheDocument()
    })
  })

  describe('fallback behavior', () => {
    it('shows fallback message when no content is provided', () => {
      const e2 = {}

      render(<PageLayout e2={e2} />)

      expect(screen.getByText('No content available')).toBeInTheDocument()
    })

    it('shows fallback when contentData is null', () => {
      const e2 = {
        contentData: null
      }

      render(<PageLayout e2={e2} />)

      expect(screen.getByText('No content available')).toBeInTheDocument()
    })
  })

  describe('e2:userUpdate event', () => {
    it('refreshes user-derived props when e2:userUpdate fires', () => {
      const e2 = {
        contentData: { type: 'writeup' },
        user: { node_id: 123, title: 'testuser', votesleft: 10, coolsleft: 3 }
      }

      render(<PageLayout e2={e2} />)
      expect(screen.getByTestId('doc-votesleft')).toHaveTextContent('10')
      expect(screen.getByTestId('doc-coolsleft')).toHaveTextContent('3')

      act(() => {
        window.dispatchEvent(new CustomEvent('e2:userUpdate', {
          detail: { votesleft: 9 }
        }))
      })
      expect(screen.getByTestId('doc-votesleft')).toHaveTextContent('9')
      expect(screen.getByTestId('doc-coolsleft')).toHaveTextContent('3')

      act(() => {
        window.dispatchEvent(new CustomEvent('e2:userUpdate', {
          detail: { coolsleft: 2 }
        }))
      })
      expect(screen.getByTestId('doc-coolsleft')).toHaveTextContent('2')
    })
  })

  describe('e2:nodeTitleUpdate event (#4224)', () => {
    it('updates the page header H1 when the node title changes in place', () => {
      const e2 = {
        contentData: { type: 'writeup' },
        user: null,
        node: { node_id: 100, type: 'writeup', title: 'Hippopotamus (thing)' }
      }
      document.title = 'Hippopotamus by jaybonci - Everything2'

      render(<PageLayout e2={e2} />)
      expect(screen.getByTestId('pageheader-title')).toHaveTextContent('Hippopotamus (thing)')

      act(() => {
        window.dispatchEvent(new CustomEvent('e2:nodeTitleUpdate', {
          detail: { title: 'Hippopotamus (idea)' }
        }))
      })
      expect(screen.getByTestId('pageheader-title')).toHaveTextContent('Hippopotamus (idea)')
      // The tab names the writeup and its author, not its type
      expect(document.title).toBe('Hippopotamus by jaybonci - Everything2')
    })

    it('updates the tab title when a page is renamed', () => {
      render(<PageLayout e2={{ contentData: { type: 'category' }, user: null, node: { node_id: 101, type: 'category', title: 'Old name' } }} />)
      act(() => {
        window.dispatchEvent(new CustomEvent('e2:nodeTitleUpdate', { detail: { title: 'New name' } }))
      })
      expect(document.title).toBe('New name - Everything2')
    })

    it('ignores an event with no title', () => {
      const e2 = {
        contentData: { type: 'writeup' },
        user: null,
        node: { node_id: 100, title: 'Hippopotamus (thing)' }
      }

      render(<PageLayout e2={e2} />)
      act(() => {
        window.dispatchEvent(new CustomEvent('e2:nodeTitleUpdate', { detail: {} }))
      })
      expect(screen.getByTestId('pageheader-title')).toHaveTextContent('Hippopotamus (thing)')
    })
  })

  describe('who created an e2node (#4733)', () => {
    it('asks the page header to hide it when the viewer set hideauthore2node', () => {
      render(<PageLayout e2={{ contentData: { type: 'e2node' }, display_prefs: { hideauthore2node: true } }} />)
      expect(screen.getByTestId('pageheader')).toHaveAttribute('data-hide-createdby', '1')
    })

    it('shows it otherwise', () => {
      render(<PageLayout e2={{ contentData: { type: 'e2node' }, display_prefs: { hideauthore2node: false } }} />)
      expect(screen.getByTestId('pageheader')).toHaveAttribute('data-hide-createdby', '0')
    })

    it('shows it when there are no display preferences (e.g. guests)', () => {
      render(<PageLayout e2={{ contentData: { type: 'e2node' } }} />)
      expect(screen.getByTestId('pageheader')).toHaveAttribute('data-hide-createdby', '0')
    })
  })

  describe('nodelets drawer on phones (#4871)', () => {
    const e2 = { contentData: { type: 'e2node' }, user: { node_id: 123, title: 'testuser' } }
    const sidebar = (container) => container.querySelector('#sidebar')

    afterEach(() => {
      useIsMobile.mockReturnValue(false)
      document.body.style.overflow = ''
    })

    it('opens the sidebar as a drawer from the bottom bar', () => {
      useIsMobile.mockReturnValue(true)
      const { container } = render(<PageLayout e2={e2} />)
      expect(sidebar(container)).not.toHaveClass('sidebar--mobile-drawer')
      expect(sidebar(container)).toHaveAttribute('role', 'complementary')

      fireEvent.click(screen.getByRole('button', { name: 'Nodelets' }))

      expect(sidebar(container)).toHaveClass('sidebar--mobile-drawer')
      expect(sidebar(container)).toHaveAttribute('role', 'dialog')
      expect(screen.getByRole('heading', { name: 'Nodelets' })).toBeInTheDocument()
      expect(screen.getByTestId('sidebar')).toBeInTheDocument()
      expect(screen.getByRole('link', { name: 'Choose your nodelets' })).toBeInTheDocument()
      expect(document.body.style.overflow).toBe('hidden')
    })

    it('closes with the close button, the backdrop and Escape', () => {
      useIsMobile.mockReturnValue(true)
      const { container } = render(<PageLayout e2={e2} />)
      const open = () => fireEvent.click(screen.getByRole('button', { name: 'Nodelets' }))

      open()
      fireEvent.click(screen.getByRole('button', { name: 'Close nodelets' }))
      expect(sidebar(container)).not.toHaveClass('sidebar--mobile-drawer')
      expect(document.body.style.overflow).toBe('')

      open()
      fireEvent.click(container.querySelector('.mobile-modal-overlay'))
      expect(sidebar(container)).not.toHaveClass('sidebar--mobile-drawer')

      open()
      fireEvent.keyDown(document, { key: 'Escape' })
      expect(sidebar(container)).not.toHaveClass('sidebar--mobile-drawer')
    })

    it('has no drawer on desktop', () => {
      const { container } = render(<PageLayout e2={e2} />)
      expect(screen.queryByRole('button', { name: 'Nodelets' })).not.toBeInTheDocument()
      expect(sidebar(container)).not.toHaveClass('sidebar--mobile-drawer')
      expect(sidebar(container)).toHaveAttribute('role', 'complementary')
    })
  })

  it("the bottom bar's chat follows them into another room", () => {
    useIsMobile.mockReturnValue(true)
    render(<PageLayout e2={{ user: { node_id: 1, title: 'root', in_room: 7 } }} />)
    const bar = screen.getByRole('button', { name: 'Nodelets' })
    expect(bar.dataset).toMatchObject({ room: '7', users: '0' })
    fireEvent.doubleClick(screen.getByTestId('sidebar'))
    expect(bar.dataset).toMatchObject({ room: '555', users: '3' })
    useIsMobile.mockReturnValue(false)
  })

  describe('edge cases', () => {
    it('handles e2 with only user data', () => {
      const e2 = {
        user: { node_id: 123, title: 'testuser' }
      }

      render(<PageLayout e2={e2} />)

      expect(screen.getByText('No content available')).toBeInTheDocument()
    })

    it('handles contentData with empty object', () => {
      const e2 = {
        contentData: {}
      }

      render(<PageLayout e2={e2} />)

      // Empty object is truthy, so should render DocumentComponent
      expect(screen.getByTestId('document-component')).toBeInTheDocument()
    })
  })
})
