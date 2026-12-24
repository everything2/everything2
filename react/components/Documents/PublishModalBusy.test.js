import React from 'react'
import { render, screen, fireEvent, waitFor, act } from '@testing-library/react'
import PublishModal from './PublishModal'

describe('PublishModal, while publishing', () => {
  const draft = { node_id: 88, title: 'my draft' }
  let originalLocation
  let publishAnswer

  beforeEach(() => {
    originalLocation = window.location
    delete window.location
    window.location = { href: '' }
    const ok = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
    global.fetch = jest.fn((url) => {
      if (/writeuptypes/.test(url)) return ok({ success: true, writeuptypes: [{ node_id: 5, title: 'thing' }] })
      if (/\/parent$/.test(url)) return ok({ success: true, e2node: { node_id: 70, title: 'my draft' } })
      if (/\/publish$/.test(url)) return new Promise((resolve) => { publishAnswer = (body) => resolve({ ok: true, status: 200, json: async () => body }) })
      return ok({ success: true, options: [], findings: [] })
    })
  })
  afterEach(() => {
    window.location = originalLocation
    delete global.fetch
  })

  const publishes = () => global.fetch.mock.calls.filter(([url]) => /\/(parent|publish)$/.test(url)).length

  const startPublishing = async () => {
    render(<PublishModal draft={draft} onClose={() => {}} />)
    await screen.findByRole('option', { name: 'thing' })
    fireEvent.click(screen.getByRole('button', { name: 'Publish' }))
    await waitFor(() => expect(publishes()).toBe(2))
    const busy = screen.getByRole('button', { name: 'Publishing...' })
    expect(busy).toBeDisabled()
    expect(busy.querySelector('.fa-spin')).toBeInTheDocument()
  }

  it('sends nothing more when Enter is pressed in the title', async () => {
    await startPublishing()
    fireEvent.keyDown(screen.getByDisplayValue('my draft'), { key: 'Enter' })
    await act(async () => {})
    expect(publishes()).toBe(2)
  })

  it('stays busy once published, while the e2node loads', async () => {
    await startPublishing()
    publishAnswer({ success: true })
    await waitFor(() => expect(window.location.href).toBe('/title/my%20draft'))
    await act(async () => {})
    expect(screen.getByRole('button', { name: 'Publishing...' })).toBeDisabled()
  })

  it('comes back with the error when it is refused', async () => {
    await startPublishing()
    publishAnswer({ success: 0, error: 'publish_not_allowed', message: 'not today' })
    expect(await screen.findByText('not today')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Publish' })).toBeEnabled()
  })
})
