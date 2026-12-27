import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import YourInsuredWriteups from './YourInsuredWriteups'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/your_insured_writeups': answer }); return render(<YourInsuredWriteups />) }

describe('YourInsuredWriteups', () => {
  it('lists what you insured', async () => {
    const { container } = show({ success: 1, writeups: [{ node_id: 7, title: 'safe (idea)', type: 'draft' }] })
    expect(await screen.findByText('safe (idea)')).toHaveAttribute('href', '/node/7')
    expect(container.textContent).toContain('Total: 1 insured writeup')
    expect(container.textContent).not.toContain('writeups')
  })

  it('says when there are none', async () => {
    show({ success: 1, writeups: [] })
    expect(await screen.findByText('You have no insured writeups')).toBeInTheDocument()
    expect(screen.getByText(/Total: 0 insured writeups/)).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Editors only' })
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })
})
