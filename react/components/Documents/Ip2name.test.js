import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import Ip2name from './Ip2name'

afterEach(() => { delete global.fetch; openAt() })

describe('Ip2name', () => {
  it('asks for nothing until there is an address, then goes to it', () => {
    openAt('?node_id=9')
    const fetch = mockApi()
    const { container } = render(<Ip2name />)
    expect(fetch).not.toHaveBeenCalled()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: '192.0.2.7' } })
    fireEvent.submit(container.querySelector('form'))
    expect(window.location.href).toBe('/title/Page?node_id=9&ipaddy=192.0.2.7')
  })

  it('lists who has used the address', async () => {
    openAt('?ipaddy=192.0.2.7')
    const fetch = mockApi({ '/api/ip2name': { success: 1, results: [{ node_id: 5, title: 'alice' }] } })
    render(<Ip2name />)
    expect(await screen.findByText('alice')).toBeInTheDocument()
    expect(fetch.mock.calls[0][0]).toBe('/api/ip2name?ipaddy=192.0.2.7')
    expect(screen.getByDisplayValue('192.0.2.7')).toBeInTheDocument()
  })

  it('shows the refusal', async () => {
    openAt('?ipaddy=192.0.2.7')
    mockApi({ '/api/ip2name': { success: 0, error: 'Administrators only' } })
    render(<Ip2name />)
    expect(await screen.findByText('Administrators only')).toBeInTheDocument()
  })
})
