import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import EverythingObscureWriteups from './EverythingObscureWriteups'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/obscure_writeups': answer }); return render(<EverythingObscureWriteups />) }

describe('EverythingObscureWriteups', () => {
  it('lists them, each linked to its place on the page', async () => {
    const { container } = show({ success: 1, writeups: [
      { node_id: 1, title: 'one (idea)', parent_title: 'one', author: 'Alice B', author_id: 10 },
      { node_id: 2, title: 'two (thing)', parent_title: 'two', author: 'Bob', author_id: 20 }
    ] })
    expect(await screen.findByText('"one (idea)"')).toHaveAttribute('href', '/title/one#Alice%20B')
    expect(screen.getByText('Bob')).toBeInTheDocument()
    expect(container.textContent).toContain('writeups with zero reputation')
    expect(container.textContent).toContain('randomly selected')
    expect(container.textContent).not.toContain("Everything's Obscure Writeups") // the page header has the title (#4743)
  })

  it('says when there are none', async () => {
    show({ success: 1, writeups: [] })
    expect(await screen.findByText('No obscure writeups found at this time.')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
