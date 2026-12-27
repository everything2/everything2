import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import GoOutside from './GoOutside'

afterEach(() => { delete global.fetch })

const show = (answer) => { const fetch = mockApi({ '/api/chatroom/go_outside': answer }); return { fetch, ...render(<GoOutside />) } }

describe('GoOutside', () => {
  it('steps outside once, and tells the sidebar', async () => {
    const heard = jest.fn()
    window.addEventListener('e2:otherUsersUpdate', heard)
    const answer = { success: 1, room_name: 'outside', otherUsersData: { currentRoomId: 0 } }
    const { fetch, rerender } = show(answer)
    expect(await screen.findByText('You step outside. You see many noders here.')).toBeInTheDocument()
    rerender(<GoOutside />)
    expect(fetch.mock.calls.map(([url, { method }]) => [url, method])).toEqual([['/api/chatroom/go_outside', 'POST']])
    expect(heard.mock.calls.map(([event]) => event.detail)).toEqual([answer])
    window.removeEventListener('e2:otherUsersUpdate', heard)
  })

  it('is locked in', async () => {
    const { container } = show({ success: 0, locked_in: 1, remaining_time: 7, error: 'You cannot change rooms for 7 minutes.' })
    expect(await screen.findByText('You cannot change rooms for 7 minutes.')).toBeInTheDocument()
    expect(container.querySelector('.go-outside__success-box')).toBeNull()
    expect(container.textContent).toContain('You can still send private messages, however, or talk to people in your current room.')
  })

  it("doesn't say so when the request fails", async () => {
    global.fetch = jest.fn(() => Promise.reject(new Error('offline')))
    const { container } = render(<GoOutside />)
    expect(await screen.findByText('Could not load this page. Please try again.')).toBeInTheDocument()
    expect(container.textContent).not.toContain('You step outside')
  })
})
