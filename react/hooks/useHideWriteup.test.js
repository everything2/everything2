import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { useHideWriteup } from './useHideWriteup'
import { reportClientError } from '../utils/reportClientError'

jest.mock('../utils/reportClientError')

const writeup = { node_id: 7, title: 'Coffee', author: 'root', notnew: false }
const Page = ({ onChanged, which }) => {
  const { ask, dialog } = useHideWriteup(onChanged)
  return <><button onClick={() => ask(which)}>eye</button>{dialog}</>
}

describe('useHideWriteup', () => {
  const onChanged = jest.fn()
  const open = (which = writeup) => {
    render(<Page onChanged={onChanged} which={which} />)
    fireEvent.click(screen.getByText('eye'))
  }
  const press = (name) => fireEvent.click(screen.getByRole('button', { name }))
  const answer = (body) => { global.fetch = jest.fn(async () => ({ json: async () => body })) }

  beforeEach(() => { onChanged.mockClear(); reportClientError.mockClear(); answer({ node_id: 7, notnew: true }) })
  afterEach(() => { delete global.fetch })

  it('asks first, and says which writeup and what happens', () => {
    open()
    const dialog = screen.getByRole('dialog', { name: 'Hide from New Writeups' })
    expect(dialog).toHaveTextContent("Coffee by root won't be listed in New Writeups any more")
    expect(global.fetch).not.toHaveBeenCalled()

    press('Cancel')
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('hides it, tells the list, and closes', async () => {
    open()
    press('Hide')
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())
    expect(global.fetch).toHaveBeenCalledWith('/api/hidewriteups/7/action/hide', { method: 'POST', credentials: 'same-origin' })
    expect(onChanged.mock.calls).toEqual([[7, true]])
  })

  it('shows one that is hidden', async () => {
    answer({ node_id: 7, notnew: false })
    open({ ...writeup, notnew: true })
    expect(screen.getByRole('dialog', { name: 'Show in New Writeups' })).toHaveTextContent('Coffee by root will be listed')
    press('Show')
    await waitFor(() => expect(onChanged.mock.calls).toEqual([[7, false]]))
    expect(global.fetch.mock.calls[0][0]).toBe('/api/hidewriteups/7/action/show')
  })

  it("stays open and says so when it didn't work, and can be tried again", async () => {
    global.fetch = jest.fn(async () => { throw new TypeError('Failed to fetch') })
    open()
    press('Hide')
    expect(await screen.findByRole('alert')).toHaveTextContent("That didn't work")
    expect(reportClientError).toHaveBeenCalledTimes(1)
    expect(onChanged).not.toHaveBeenCalled()

    answer({ node_id: 7, notnew: true })
    press('Hide')
    await waitFor(() => expect(onChanged).toHaveBeenCalledWith(7, true))
  })

  it("gives the server's own reason when there is one", async () => {
    answer({ success: 0, error: 'This only answers POST' })
    open()
    press('Hide')
    expect(await screen.findByRole('alert')).toHaveTextContent('This only answers POST')
    expect(reportClientError).not.toHaveBeenCalled()
  })
})
