import React from 'react'
import { render, screen, act } from '@testing-library/react'
import { showTab } from '../../test-utils'
import NewWriteups from './NewWriteups'

jest.mock('../WriteupEntry', () => ({ entry }) => <li>{entry.title}</li>)

describe('NewWriteups refreshing', () => {
  const list = (...titles) => titles.map((title, node_id) => ({ node_id, title }))
  const show = (user) => render(<NewWriteups nodeletIsOpen user={user} limit={10} newWriteups={list('Coffee')} />)
  const wait = (ms) => act(async () => { await jest.advanceTimersByTimeAsync(ms) })

  beforeEach(() => {
    jest.useFakeTimers()
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => list('Tea', 'Coffee') }))
  })
  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  it('gets the list again every five minutes for a member', async () => {
    show({ guest: false })
    await wait(299000)
    expect(global.fetch).not.toHaveBeenCalled()
    await wait(1000)
    expect(screen.getByText('Tea')).toBeInTheDocument()
  })

  it('leaves guests with the list the page came with', async () => {
    show({ guest: true })
    await wait(300000)
    await showTab(false)
    await showTab(true)
    expect(global.fetch).not.toHaveBeenCalled()
    expect(screen.getByText('Coffee')).toBeInTheDocument()
  })
})
