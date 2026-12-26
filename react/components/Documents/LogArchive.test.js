import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import LogArchive from './LogArchive'

afterEach(() => { delete global.fetch; openAt() })

const log = (id, title, author = 'alice') => ({
  writeup_id: id, writeup_title: `${title} (log)`, writeup_type: 'log', author_id: 7, author_title: author,
  parent_id: id + 1000, parent_title: title, createtime: '2003-02-05 10:00:00'
})
const archive = (over = {}) => ({
  success: 1, month: 2, year: 2003, min_year: 1997, max_year: 2026,
  day_logs: [log(1, 'February 5, 2003')], dream_logs: [], editor_logs: [], root_logs: [log(2, 'root log: February 2003', 'root')],
  ...over
})
const show = async (answer, search = '') => {
  openAt(search)
  const fetch = mockApi({ '/api/log_archive': answer })
  const view = render(<LogArchive />)
  await screen.findByText('Select Month and Year:')
  return { ...view, fetch }
}
const around = (container) => [...container.querySelectorAll('.log-archive__nav-links a')]
  .map((a) => [a.textContent.trim(), a.getAttribute('href')])

describe('LogArchive', () => {
  it('shows the month in the address', async () => {
    const { container, fetch } = await show(archive(), '?node_id=1925715&m=2&y=2003')
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/log_archive?m=2&y=2003'])
    expect(screen.getByText('February 5, 2003')).toBeInTheDocument()
    expect(screen.getByText('root log: February 2003')).toBeInTheDocument()
    expect(screen.getByText('No editor logs found')).toBeInTheDocument()
    expect(screen.queryByText('Dream Logs')).toBeNull()
    const [month, year] = container.querySelectorAll('select')
    expect([month.value, year.value]).toEqual(['2', '2003'])
    expect(year.options).toHaveLength(30)
    expect(around(container)).toEqual([
      ['« January 2003', '/title/Page?node_id=1925715&m=1&y=2003'],
      ['March 2003 »', '/title/Page?node_id=1925715&m=3&y=2003'],
    ])
  })

  it('goes from January to the December before, and from December to the January after', async () => {
    const { container, unmount } = await show(archive({ month: 1 }))
    expect(around(container)[0]).toEqual(['« December 2002', '/title/Page?m=12&y=2002'])
    unmount()
    const december = await show(archive({ month: 12 }))
    expect(around(december.container)[1]).toEqual(['January 2004 »', '/title/Page?m=1&y=2004'])
  })

  it('stops at the first and last years', async () => {
    const { container, unmount } = await show(archive({ month: 1, year: 1997 }))
    expect(around(container).map(([text]) => text)).toEqual(['February 1997 »'])
    unmount()
    const last = await show(archive({ month: 12, year: 2026 }))
    expect(around(last.container).map(([text]) => text)).toEqual(['« November 2026'])
  })

  it('goes to the month chosen in the form', async () => {
    const { container } = await show(archive(), '?m=2&y=2003')
    const [month, year] = container.querySelectorAll('select')
    fireEvent.change(month, { target: { value: '11' } })
    fireEvent.change(year, { target: { value: '2001' } })
    fireEvent.submit(month.form)
    expect(window.location.href).toBe('/title/Page?m=11&y=2001')
  })

  it('says when it could not load', async () => {
    global.fetch = jest.fn(() => Promise.reject(new Error('offline')))
    render(<LogArchive />)
    expect(await screen.findByText(/Could not load this page/)).toBeInTheDocument()
  })
})
