import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import TheCatwalk from './TheCatwalk'

afterEach(() => { delete global.fetch; openAt() })

// Guests never reach this page: the server sends them to the login page (#4895).
const catwalk = (over = {}) => ({
  success: 1,
  stylesheets: [{ node_id: 30, title: 'jukka emulation', author: { node_id: 113, title: 'root' }, createtime: '2005-03-01 00:00:00' }],
  current_style: null, has_custom_style: false, current_sort: '0',
  filter: { user_name: '', is_not: false }, pagination: { offset: 0, limit: 100, total: 1 },
  ...over
})
const show = async (answer = catwalk(), search = '') => {
  openAt(search)
  const fetch = mockApi({ '/api/the_catwalk': answer, '/api/customstyle/clear': { success: 1 } })
  const view = render(<TheCatwalk />)
  await screen.findByText(/every stylesheet ever submitted/)
  return { ...view, fetch }
}

describe('TheCatwalk', () => {
  it('lists the stylesheets', async () => {
    const { container, fetch } = await show()
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/the_catwalk'])
    expect(screen.getByText('jukka emulation')).toHaveAttribute('href', '/node/30')
    expect(container.textContent).toContain('Showing items 1 to 1 of 1.')
    expect([...container.querySelectorAll('option')].map((o) => o.value)).toEqual(['0', 'nameA', 'nameD', 'createA', 'createD'])
    expect(screen.queryByRole('button', { name: /clear my custom style/i })).toBeNull()
  })

  it('takes the sort, filter and page from the address, and keeps them from page to page', async () => {
    const { container, fetch } = await show(catwalk({
      current_sort: 'nameD', filter: { user_name: 'root', is_not: true }, pagination: { offset: 100, limit: 100, total: 250 }
    }), '?ListNodesOfType_Sort=nameD&filter_user_not=1&filter_user=root&next=100')
    expect(fetch.mock.calls[0][0]).toBe('/api/the_catwalk?ListNodesOfType_Sort=nameD&filter_user=root&filter_user_not=1&next=100')
    expect(container.querySelector('select').value).toBe('nameD')
    expect(screen.getByPlaceholderText('username')).toHaveValue('root')
    expect(container.querySelector('.catwalk__checkbox').checked).toBe(true)
    expect(container.querySelector('.catwalk__filter-desc').textContent).toContain('Not created by root')
    expect([...container.querySelectorAll('.catwalk__pagination a')].map((a) => a.getAttribute('href'))).toEqual([0, 200].map((next) =>
      `/title/Page?ListNodesOfType_Sort=nameD&filter_user_not=1&filter_user=root&next=${next}`))
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/the_catwalk': { success: 0, error: 'Login required' } })
    render(<TheCatwalk />)
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })

  // #4401: a POST, then a reload so the cleared style drops from the page around it
  it('clears a custom style through the API, then reloads', async () => {
    const { fetch } = await show(catwalk({ has_custom_style: true }))
    window.location.reload = jest.fn()
    fireEvent.click(screen.getByRole('button', { name: /clear my custom style/i }))
    await waitFor(() => expect(window.location.reload).toHaveBeenCalled())
    expect(fetch).toHaveBeenCalledWith('/api/customstyle/clear', expect.objectContaining({ method: 'POST' }))
  })
})
