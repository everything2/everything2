import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import DisplayCategories from './DisplayCategories'

afterEach(() => { delete global.fetch; openAt() })

const listing = {
  success: 1, page: 2, pageSize: 50, hasMore: true, maintainerName: 'root', sortOrder: 'm',
  categories: [
    { node_id: 10, title: 'Coffee Culture', maintainer_id: 5, maintainer_name: 'Everyone', can_contribute: true, is_public: true, is_usergroup: false }
  ]
}

describe('DisplayCategories', () => {
  it('asks for the page, maintainer and order in the address', async () => {
    openAt('?p=2&m=root&o=m')
    const fetch = mockApi({ '/api/display_categories': listing })
    render(<DisplayCategories user={{}} />)
    expect(screen.queryByText('No categories found!')).toBeNull()
    expect(await screen.findByText('Coffee Culture')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/display_categories?p=2&m=root&o=m')
    expect(screen.getByDisplayValue('root')).toBeInTheDocument()
  })

  it('moves through the pages, keeping the filter', async () => {
    openAt('?p=2&m=root&o=m')
    mockApi({ '/api/display_categories': listing })
    render(<DisplayCategories user={{}} />)
    await screen.findByText('Coffee Culture')
    expect(screen.getByRole('link', { name: /next/i }).getAttribute('href')).toBe('/title/Page?p=3&m=root&o=m')
    expect(screen.getByRole('link', { name: /prev/i }).getAttribute('href')).toBe('/title/Page?p=1&m=root&o=m')
  })

  it('starts from the first page when the filter changes', async () => {
    openAt('?p=2&m=root&o=m')
    mockApi({ '/api/display_categories': listing })
    const { container } = render(<DisplayCategories user={{}} />)
    await screen.findByText('Coffee Culture')
    fireEvent.change(screen.getByDisplayValue('root'), { target: { value: 'normaluser1' } })
    fireEvent.submit(container.querySelector('form'))
    expect(window.location.href).toBe('/title/Page?m=normaluser1&o=m')
  })

  it('says so when there are none, or the request fails', async () => {
    mockApi({ '/api/display_categories': { ...listing, categories: [] } })
    const { unmount } = render(<DisplayCategories user={{}} />)
    expect(await screen.findByText('No categories found!')).toBeInTheDocument()
    unmount()
    mockApi({ '/api/display_categories': { success: 0, error: 'nope' } })
    render(<DisplayCategories user={{}} />)
    expect(await screen.findByText('nope')).toBeInTheDocument()
  })

  it.each([[{ guest: true }, false], [{ guest: false }, true], [undefined, true]])(
    'shows the "Can I Contribute?" column to members (%j: %s) (#4390)', async (user, shown) => {
      mockApi({ '/api/display_categories': listing })
      render(<DisplayCategories user={user} />)
      await screen.findByText('Coffee Culture')
      expect(!!screen.queryByText('Can I Contribute?')).toBe(shown)
    })
})
