import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import YourFilledNodeshells from './YourFilledNodeshells'

afterEach(() => { delete global.fetch })

const show = (answer) => { mockApi({ '/api/nodeshells/filled': answer }); return render(<YourFilledNodeshells />) }

describe('YourFilledNodeshells', () => {
  it.each([
    [['a filled node'], '1 nodeshell created by you which has been filled by someone else:'],
    [['a filled node', 'b filled node'], '2 nodeshells created by you which have been filled by someone else:'],
  ])('lists %j', async (titles, text) => {
    const { container } = show({ success: 1, nodeshells: titles.map((title, i) => ({ node_id: 40 + i, title })) })
    expect(await screen.findByText('a filled node')).toHaveAttribute('href', '/node/40')
    expect(container.querySelectorAll('p')[1].textContent).toBe(text)
  })

  it('says when there are none', async () => {
    show({ success: 1, nodeshells: [] })
    expect(await screen.findByText('No filled nodeshells found.')).toBeInTheDocument()
  })

  it('shows a refusal', async () => {
    show({ success: 0, error: 'Login required' })
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
