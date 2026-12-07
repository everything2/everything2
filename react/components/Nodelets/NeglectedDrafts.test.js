import React from 'react'
import { render, screen } from '@testing-library/react'
import NeglectedDrafts from './NeglectedDrafts'

jest.mock('../NodeletContainer', () => ({ title, children }) => <div><h2>{title}</h2>{children}</div>)
jest.mock('../WriteupEntry', () => ({ entry, metadata }) => <li>{entry.title}{metadata}</li>)

describe('NeglectedDrafts', () => {
  it('renders nothing when the page has no drafts data (members who are not editors)', () => {
    const { container } = render(<NeglectedDrafts id="neglected_drafts" />)
    expect(container).toBeEmptyDOMElement()
  })

  it('lists the drafts, and "(none)" for an empty or missing list', () => {
    const { rerender } = render(
      <NeglectedDrafts neglectedDrafts={{ editor: [{ node_id: 1, title: 'A waiting draft', days: 4 }], author: [] }} />
    )
    expect(screen.getByText('A waiting draft')).toHaveTextContent('[4 days]')
    expect(screen.getAllByText('(none)')).toHaveLength(1)

    rerender(<NeglectedDrafts neglectedDrafts={{}} />)
    expect(screen.getByText('Editor neglect')).toBeInTheDocument()
    expect(screen.getAllByText('(none)')).toHaveLength(2)
  })
})
