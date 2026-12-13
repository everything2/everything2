import React from 'react'
import { render, screen } from '@testing-library/react'
import AdminSectionLinks from './AdminSectionLinks'
import CESectionLinks from './CESectionLinks'

// Node Parameter Editor is admin-only (its page and API both check), so its link lives in the
// Admin section, under its restricted_superdoc type (#4874).
describe('Node Parameter Editor link', () => {
  it('is in the Admin section, for the current node', () => {
    render(<AdminSectionLinks isBorged={false} nodeId={123} />)
    const link = screen.getByRole('link', { name: 'Parameter Editor' })
    expect(link.getAttribute('href')).toMatch(/^\/node\/restricted_superdoc\/Node(%20| )Parameter(%20| )Editor/)
    expect(link.getAttribute('href')).toContain('for_node=123')
  })

  it('works without a current node', () => {
    render(<AdminSectionLinks isBorged={false} />)
    const link = screen.getByRole('link', { name: 'Parameter Editor' })
    expect(link.getAttribute('href')).not.toContain('for_node')
  })

  it('is not in the CE section editors see', () => {
    render(<CESectionLinks currentMonth={0} currentYear={2026} isUserNode={false} nodeTitle="Test" />)
    expect(screen.queryByRole('link', { name: 'Parameter Editor' })).toBeNull()
    expect(screen.getByRole('link', { name: 'Content Reports' })).toBeInTheDocument()
  })
})
