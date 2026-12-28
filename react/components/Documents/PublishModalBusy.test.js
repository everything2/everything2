import React from 'react'
import { render, screen, fireEvent, waitFor, act } from '@testing-library/react'
import PublishModal from './PublishModal'

describe('PublishModal, while loading and publishing', () => {
  const draft = { node_id: 88, title: 'my draft' }
  let originalLocation
  let publishAnswer
  let typesAnswer

  beforeEach(() => {
    originalLocation = window.location
    delete window.location
    window.location = { href: '' }
    const ok = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
    global.fetch = jest.fn((url) => {
      if (/writeuptypes/.test(url)) return typesAnswer || ok({ success: true, writeuptypes: [{ node_id: 5, title: 'thing' }] })
      if (/\/parent$/.test(url)) return ok({ success: true, e2node: { node_id: 70, title: 'my draft' } })
      if (/\/publish$/.test(url)) return new Promise((resolve) => { publishAnswer = (body) => resolve({ ok: true, status: 200, json: async () => body }) })
      return ok({ success: true, options: [], findings: [] })
    })
  })
  afterEach(() => {
    typesAnswer = undefined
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

  it('waits for the writeup types before it can publish', async () => {
    let load
    typesAnswer = new Promise((resolve) => { load = (body) => resolve({ ok: true, status: 200, json: async () => body }) })
    render(<PublishModal draft={draft} onClose={() => {}} />)
    const publish = screen.getByRole('button', { name: 'Publish' })
    expect(publish).toBeDisabled()
    fireEvent.keyDown(screen.getByDisplayValue('my draft'), { key: 'Enter' })
    await act(async () => {})
    expect(screen.queryByText('Please select a writeup type')).not.toBeInTheDocument()

    load({ success: true, writeuptypes: [{ node_id: 5, title: 'thing' }] })
    await waitFor(() => expect(publish).toBeEnabled())
    fireEvent.click(publish)
    await waitFor(() => expect(publishes()).toBe(2))
  })

  it('says a type is missing when the types could not be loaded', async () => {
    typesAnswer = Promise.resolve({ ok: true, status: 200, json: async () => ({ success: 0 }) })
    render(<PublishModal draft={draft} onClose={() => {}} />)
    await waitFor(() => expect(screen.getByRole('button', { name: 'Publish' })).toBeEnabled())
    fireEvent.click(screen.getByRole('button', { name: 'Publish' }))
    expect(await screen.findByText('Please select a writeup type')).toBeInTheDocument()
    expect(publishes()).toBe(0)
  })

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
