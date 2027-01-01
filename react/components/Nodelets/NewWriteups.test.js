import React from 'react'
import { render, screen, act, fireEvent, waitFor, within } from '@testing-library/react'
import { showTab } from '../../test-utils'
import NewWriteups from './NewWriteups'
import { announceHidden } from '../../hooks/useHideWriteup'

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

describe('hiding from New Writeups', () => {
  const entry = { node_id: 7, title: 'Coffee (thing)', parent: { node_id: 6, title: 'Coffee' }, author: { node_id: 5, title: 'root' }, writeuptype: 'thing', notnew: false }
  const show = (editor) => render(<NewWriteups nodeletIsOpen user={{ guest: false, editor }} limit={10} newWriteups={[entry]} />)
  afterEach(() => { delete global.fetch })

  it('changes the eye as soon as the server has answered', async () => {
    global.fetch = jest.fn(async () => ({ json: async () => ({ node_id: 7, notnew: true }) }))
    show(true)
    fireEvent.click(screen.getByRole('button', { name: 'Hide from New Writeups' }))
    const dialog = screen.getByRole('dialog')
    expect(dialog).toHaveTextContent('Coffee by root')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Hide' }))
    await waitFor(() => expect(screen.getByRole('button', { name: 'Show in New Writeups' })).toBeInTheDocument())
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument()
  })

  it('changes it when the writeup was hidden somewhere else on the page', () => {
    show(true)
    act(() => announceHidden('7', 1))
    expect(screen.getByRole('button', { name: 'Show in New Writeups' })).toBeInTheDocument()
  })

  it('is for editors only', () => {
    show(false)
    expect(screen.queryByRole('button', { name: 'Hide from New Writeups' })).not.toBeInTheDocument()
  })
})
