import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import MyRecentWriteups from './MyRecentWriteups'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/my_recent_writeups': answer }); return render(<MyRecentWriteups user={{ node_id: 42 }} />) }

describe('MyRecentWriteups', () => {
  it.each([[0, '0 writeups.'], [1, '1 writeup.'], [3, '3 writeups.']])('counts %i', async (writeup_count, text) => {
    const { container } = show({ success: 1, writeup_count })
    expect(await screen.findByText('you')).toHaveAttribute('href', '/?node_id=42')
    expect(container.textContent).toMatch(/^Since one year ago, on \w+, \w+ \d+, \d{4}, you have published /)
    expect(container.textContent.endsWith(`you have published ${text}`)).toBe(true)
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
