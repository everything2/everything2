import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import E2Rot13Encoder from './E2Rot13Encoder'

afterEach(() => { delete global.fetch; openAt() })

const box = () => document.querySelector('textarea')

describe('E2Rot13Encoder', () => {
  it('starts empty, and turns text both ways', () => {
    const fetch = mockApi()
    render(<E2Rot13Encoder />)
    expect(box().value).toBe('')
    expect(fetch).not.toHaveBeenCalled()
  })

  it('starts with the text of the writeup in ?lastnode_id=', async () => {
    openAt('?lastnode_id=42')
    const fetch = mockApi({ '/api/writeups/42': { node_id: 42, doctext: 'Uryyb' } })
    render(<E2Rot13Encoder />)
    await waitFor(() => expect(box().value).toBe('Uryyb'))
    expect(fetch.mock.calls[0][0]).toBe('/api/writeups/42')
  })

  it('stays empty when that is not a writeup', async () => {
    openAt('?lastnode_id=43')
    const fetch = mockApi()
    render(<E2Rot13Encoder />)
    await waitFor(() => expect(fetch).toHaveBeenCalled())
    await new Promise((done) => setTimeout(done))
    expect(box().value).toBe('')
  })
})
