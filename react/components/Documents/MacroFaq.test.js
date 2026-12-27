import React from 'react'
import { render, screen } from '@testing-library/react'
import MacroFaq from './MacroFaq'
import { mockPage, showPage } from '../../test-utils'

const show = (user, macros = []) => showPage(<MacroFaq user={user} />, '/api/preferences/macros', { success: 1, macros })
const NOT_YET = '(Note: you are not allowed to use macros yet)'

describe('MacroFaq', () => {
  afterEach(() => { delete global.fetch })

  it('asks a guest to log in, without asking for their macros', () => {
    const fetch = mockPage('/api/preferences/macros', { success: 1, macros: [] })
    const { container } = render(<MacroFaq user={{ guest: true, title: 'Guest User' }} />)
    expect(screen.getByText('Log in to see your macros.')).toBeInTheDocument()
    expect(screen.getByText(NOT_YET)).toBeInTheDocument()
    expect(container.textContent).toContain('/macro newbie your_username')
    expect(fetch).not.toHaveBeenCalled()
  })

  it("lists an editor's macros, a line at a time", async () => {
    const { container } = await show({ editor: true, title: 'Some User' }, [{ name: 'hi', text: '/say one\n/say two' }])
    expect(screen.queryByText(NOT_YET)).toBeNull()
    expect(container.querySelector('.macro-faq__macro-text').innerHTML).toBe('/say one<br>/say two')
    expect(container.textContent).toContain('/macro newbie Some_User')
    expect(screen.getByRole('link', { name: 'Content Editors' })).toHaveAttribute('href', '/node/usergroup/Content%20Editors')
    expect(screen.getByRole('link', { name: 'gods' })).toHaveAttribute('href', '/node/usergroup/gods')
  })

  it('tells a member they have none, and may not use them yet', async () => {
    await show({ editor: false, title: 'member' })
    expect(screen.getByText('You have no macros defined.')).toBeInTheDocument()
    expect(screen.getByText(NOT_YET)).toBeInTheDocument()
  })

  it("says so when they can't be loaded, and still shows the rest", async () => {
    await showPage(<MacroFaq user={{ editor: true, title: 'x' }} />, '/api/preferences/macros', { success: 0, error: 'Not today' })
    expect(screen.getByText('Not today')).toBeInTheDocument()
    expect(screen.getByText('Who can use macros?', { exact: false })).toBeInTheDocument()
  })
})
