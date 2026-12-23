import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TopicArchive from './TopicArchive'

afterEach(() => { delete global.fetch; openAt() })

describe('TopicArchive', () => {
  it('shows the page in ?startat= and links to those around it', async () => {
    openAt('?startat=50')
    const fetch = mockApi({ '/api/topic_archive': {
      success: 1, startat: 50, pageSize: 50, totalCount: 160, hasNext: true, hasPrev: true,
      entries: [{ time: '2026-06-10 15:26:16', details: "root changed room topic to 'hello'" }]
    } })
    const { container } = render(<TopicArchive />)
    expect(await screen.findByText(/changed room topic to 'hello'/)).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/topic_archive?startat=50')
    const links = [...container.querySelectorAll('a')].map((a) => a.getAttribute('href'))
    expect(links).toContain('/title/Page?startat=0')
    expect(links).toContain('/title/Page?startat=100')
  })

  it('shows the error', async () => {
    mockApi({ '/api/topic_archive': { success: 0, error: 'Login required' } })
    render(<TopicArchive />)
    expect(await screen.findByText(/Login required/)).toBeInTheDocument()
  })
})
