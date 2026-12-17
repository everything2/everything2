import React from 'react'
import { fireEvent, render, screen } from '@testing-library/react'
import MobileProfileMenu from './MobileProfileMenu'

const user = { title: 'testuser', level: 3, experience: 120, votesleft: 5, coolsleft: 1 }
const openMenu = () => fireEvent.click(screen.getByRole('button', { name: 'User menu' }))

describe('MobileProfileMenu', () => {
  it('shows the member and the usual links', () => {
    render(<MobileProfileMenu user={user} />)
    openMenu()
    expect(screen.getByText('testuser')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /Profile/ })).toHaveAttribute('href', '/user/testuser')
    expect(screen.getByRole('link', { name: /Settings/ })).toHaveAttribute('href', '/title/Settings')
    expect(screen.getByRole('button', { name: /Log Out/ })).toBeInTheDocument()
  })
})
