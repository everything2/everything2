import React from 'react'
import { render, screen, waitForElementToBeRemoved } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import WhatDoesWhat from './WhatDoesWhat'

// Mock LinkNode component
jest.mock('../LinkNode', () => {
  return function MockLinkNode({ display, id, title }) {
    return <a data-testid="link-node" href={`/node/${id}`}>{display || title || id}</a>
  }
})

// Mock ParseLinks component
jest.mock('../ParseLinks', () => {
  return function MockParseLinks({ text }) {
    return <span data-testid="parse-links">{text}</span>
  }
})

describe('WhatDoesWhat', () => {
  afterEach(() => { delete global.fetch })

  const show = async (answer, user) => {
    mockApi({ '/api/what_does_what': { success: 1, ...answer } })
    const view = render(<WhatDoesWhat user={user} />)
    await waitForElementToBeRemoved(() => screen.queryByText('Loading...'))
    return view
  }

  const mockData = {
    sections: [
      {
        type: 'superdoc',
        nodes: [
          { node_id: 101, title: 'Sign Up', documentation: 'The document where you sign up for a new user account.' },
          { node_id: 102, title: 'Settings', documentation: null }
        ],
        docSettingId: 1001
      },
      {
        type: 'oppressor_superdoc',
        nodes: [
          { node_id: 201, title: 'Admin Tool', documentation: 'Admin-only tool' }
        ],
        docSettingId: 1002
      }
    ],
    mainDocSettingId: 999
  }

  const adminUser = { admin: true }

  it('renders section headers for each type', async () => {
    await show(mockData, adminUser)

    const headings = screen.getAllByRole('heading')
    expect(headings.length).toBe(2)
    expect(headings[0]).toHaveTextContent('superdoc')
    expect(headings[1]).toHaveTextContent('oppressor_superdoc')
  })

  it('renders nodes within each section', async () => {
    await show(mockData, adminUser)

    expect(screen.getByText('Sign Up')).toBeInTheDocument()
    expect(screen.getByText('Settings')).toBeInTheDocument()
    expect(screen.getByText('Admin Tool')).toBeInTheDocument()
  })

  it('shows documentation when available', async () => {
    await show(mockData, adminUser)

    expect(screen.getByText('The document where you sign up for a new user account.')).toBeInTheDocument()
  })

  it('shows "none" in italics when no documentation', async () => {
    await show(mockData, adminUser)

    expect(screen.getByText('none')).toBeInTheDocument()
    expect(screen.getByText('none').tagName).toBe('EM')
  })

  it('shows node IDs', async () => {
    await show(mockData, adminUser)

    expect(screen.getByText('(101)')).toBeInTheDocument()
    expect(screen.getByText('(102)')).toBeInTheDocument()
  })

  it('shows edit links for admins', async () => {
    await show(mockData, adminUser)

    // Main edit link
    expect(screen.getByText('edit/add documentation')).toBeInTheDocument()

    // Section edit links
    const editLinks = screen.getAllByText('edit documentation')
    expect(editLinks.length).toBe(2)
  })

  it('hides edit links for non-admins (user.admin false)', async () => {
    const { container } = await show(mockData, { admin: false })

    expect(container.textContent).not.toContain('edit/add documentation')
    expect(container.textContent).not.toContain('edit documentation')
  })

  it('shows admin edit links when user.admin is true', async () => {
    const { container } = await show(mockData, { admin: true })

    expect(container.textContent).toContain('edit/add documentation')
    expect(container.textContent).toContain('edit documentation')
  })

  it('does not crash and hides admin links when user prop is undefined', async () => {
    const { container } = await show(mockData, undefined)

    expect(container.textContent).toContain('Sign Up')
    expect(container.textContent).not.toContain('edit/add documentation')
    expect(container.textContent).not.toContain('edit documentation')
  })

  it('shows error message when access denied', async () => {
    await show({ success: 0, error: 'Access denied' })

    expect(screen.getByText('Access denied')).toBeInTheDocument()
  })

  it('renders alternating row classes', async () => {
    const { container } = await show(mockData, adminUser)

    const rows = container.querySelectorAll('tr')
    // First row should have oddrow class (index 0 is even, so className is oddrow)
    expect(rows[0]).toHaveClass('oddrow')
    // Second row should not have oddrow class
    expect(rows[1]).not.toHaveClass('oddrow')
  })

  it('parses E2 links in documentation text', async () => {
    const dataWithLinks = {
      sections: [
        {
          type: 'superdoc',
          nodes: [
            { node_id: 101, title: 'ENN', documentation: 'An [ENN]-style listing with 25 as the default' }
          ],
          docSettingId: 1001
        }
      ],
      mainDocSettingId: 999
    }

    await show(dataWithLinks, adminUser)

    // ParseLinks component should receive the documentation text
    const parsedContent = screen.getByTestId('parse-links')
    expect(parsedContent).toHaveTextContent('An [ENN]-style listing with 25 as the default')
  })
})
