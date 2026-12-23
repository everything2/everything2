import React from 'react'
import { render, screen } from '@testing-library/react'
import NewLogs from './NewLogs'

jest.mock('../NodeletContainer', () => ({ title, children }) => <section aria-label={title}>{children}</section>)

describe('NewLogs', () => {
  const log = (node_id, title, extra = {}) => ({
    node_id, title: `${title} (log)`, notnew: 0, writeuptype: 'log', is_log: 1,
    parent: { node_id: node_id + 1000, title }, author: { node_id: 5, title: 'alice' }, ...extra,
  })
  const page = (o = {}) => render(<NewLogs id="newlogs" showNodelet={() => {}} nodeletIsOpen daylogLinks={[]} newLogs={[]} {...o} />)

  // Daylogs are published hidden from New Writeups by default (#4941). This is where they show.
  it('lists every log it is given, hidden from New Writeups or not', () => {
    page({ newLogs: [log(1, 'December 21, 2026'), log(2, 'December 22, 2026', { notnew: 1 })] })
    expect(screen.getByRole('link', { name: 'December 21, 2026' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'December 22, 2026' })).toBeInTheDocument()
    expect(screen.queryByText('No logs!')).toBeNull()
  })

  it('says so when there are none', () => {
    page()
    expect(screen.getByText('No logs!')).toBeInTheDocument()
  })

  it("links today's log nodes and the full list", () => {
    page({ daylogLinks: [['December 22, 2026', 'Day logs for today'], ['root log: December 2026', 'root log']] })
    expect(screen.getByRole('link', { name: 'Day logs for today' })).toHaveAttribute('href', expect.stringContaining('December 22'))
    expect(screen.getByRole('link', { name: 'more' })).toHaveAttribute('href', expect.stringContaining('wutype=1871573'))
  })
})
