import React from 'react'
import { fireEvent, waitFor } from '@testing-library/react'
import { showPage } from '../../test-utils'
import ThemeNirvana from './ThemeNirvana'

const STYLES = [{ node_id: 1, title: 'Kernel Blue', author: null, is_default: 1 }, { node_id: 2, title: 'Other', author: { node_id: 9, title: 'alice' }, user_count: 7 }]
const show = (user, answer, post) => showPage(<ThemeNirvana user={user} />, '/api/customstyle/popular',
  { success: 1, stylesheets: STYLES, current_style: null, has_custom_style: false, ...answer }, post)

describe('ThemeNirvana', () => {
  it('shows the [ test ] link for a logged-in (non-guest) viewer', async () => {
    const { container } = await show({ guest: false })
    expect(container.textContent).toContain('[ test ]')
  })
  it('hides the [ test ] link for a guest viewer', async () => {
    const { container } = await show({ guest: true })
    expect(container.textContent).not.toContain('[ test ]')
  })
  it('does not crash when the user prop is undefined (treated as non-guest)', async () => {
    const { container } = await show(undefined)
    expect(container).toBeTruthy()
    expect(container.textContent).toContain('[ test ]')
  })

  // #4401: clearing a custom style POSTs to /api/customstyle/clear (was a ?clearVandalism
  // GET that mutated VARS inside buildReactData) and reloads so the cleared style drops.
  it('POSTs to /api/customstyle/clear and reloads when clearing a custom style', async () => {
    const reloadMock = jest.fn()
    const savedLocation = window.location
    delete window.location
    window.location = { reload: reloadMock }
    const post = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, message: 'Your custom theme has been cleared.' }),
    })
    try {
      const { getByRole } = await show({ guest: false }, { has_custom_style: true }, post)
      fireEvent.click(getByRole('button', { name: /clear my custom style/i }))
      await waitFor(() =>
        expect(post).toHaveBeenCalledWith('/api/customstyle/clear', expect.objectContaining({ method: 'POST' }))
      )
      await waitFor(() => expect(reloadMock).toHaveBeenCalled())
    } finally {
      window.location = savedLocation
    }
  })
})

describe('ThemeNirvana list', () => {
  it('names the default instead of counting it (#4781), and each author', async () => {
    const { container } = await show({})
    const cells = (which) => [...container.querySelectorAll(`.theme-nirvana__td--${which}`)].map((td) => td.textContent)
    expect(cells('right')).toEqual(['[default]', '7'])
    expect(cells('center')).toEqual(['—', 'alice'])
  })
  it("names the viewer's own", async () => {
    const { container } = await show({}, { current_style: { node_id: 2, title: 'Other' } })
    expect(container.querySelector('.theme-nirvana__current-style')).toHaveTextContent('Your current stylesheet is Other.')
  })
})
