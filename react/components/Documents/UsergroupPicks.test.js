import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import UsergroupPicks from './UsergroupPicks'

afterEach(() => { delete global.fetch; openAt() })

const opened = {
  success: 1,
  groups: [{ node_id: 838015, title: 'edev', count: 1 }],
  viewWeblog: 838015,
  viewGroupName: 'edev',
  entries: [{ node_id: 111, title: 'Some Writeup', timestamp: '2026-06-09 20:16:43', linker_id: 113, linker_name: 'root' }],
  skippedCount: 0
}

describe('UsergroupPicks', () => {
  it('lists the groups', async () => {
    const fetch = mockApi({ '/api/usergrouppicks': { success: 1, groups: opened.groups } })
    render(<UsergroupPicks user={{}} />)
    expect(await screen.findByText(/edev/)).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/usergrouppicks')
  })

  // The admin flag is the viewer's (e2.user.admin), not the page's (#4399)
  it.each([[{ admin: true }, true], [{ admin: false }, false], [undefined, false]])(
    'opens the group in ?view_weblog=, with unlink for admins (%j: %s)', async (user, unlink) => {
      openAt('?view_weblog=838015')
      const fetch = mockApi({ '/api/usergrouppicks': opened })
      const { container } = render(<UsergroupPicks user={user} />)
      expect(await screen.findByText('Some Writeup')).toBeInTheDocument()
      expect(fetch.mock.calls[0][0]).toBe('/api/usergrouppicks?view_weblog=838015')
      expect(/unlink/i.test(container.textContent)).toBe(unlink)
    })

  it('shows the error for a list that is not for this viewer', async () => {
    openAt('?view_weblog=5')
    mockApi({ '/api/usergrouppicks': { success: 0, groups: [], error: 'Editors only' } })
    render(<UsergroupPicks user={{}} />)
    expect(await screen.findByText(/Editors only/)).toBeInTheDocument()
  })
})
