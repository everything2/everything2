import React from 'react'
import { render, screen, fireEvent, within } from '@testing-library/react'
import NewUserImages from './NewUserImages'

describe('NewUserImages reviewing', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const image = (userId, userName) => ({ userId, userName, imageUrl: `/images/${userId}.jpg` })
  const show = async (images = [image(31, 'alice'), image(32, 'bob')]) => {
    global.fetch = jest.fn().mockResolvedValue(reply({ success: 1, images }))
    render(<NewUserImages />)
    await screen.findByText(/pending images?$/)
    expect(global.fetch.mock.calls[0][0]).toBe('/api/userimages')
  }
  const card = (name) => within(screen.getByRole('link', { name }).parentElement.parentElement)

  afterEach(() => { delete global.fetch })

  it('shows who posted each image', async () => {
    await show()
    expect(screen.getByText('2 pending images')).toBeInTheDocument()
    expect(screen.getByRole('img', { name: "alice's avatar" })).toHaveAttribute('src', '/images/31.jpg')
    expect(screen.getByRole('link', { name: 'bob' })).toHaveAttribute('href', '/user/bob')
  })

  it('has nothing to press when nothing is pending', async () => {
    await show([])
    expect(screen.getByText('No pending user images to review.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it.each([
    ['Approve', '/api/userimages/approve', 'Image approved'],
    ['Remove', '/api/userimages/delete', 'Image removed']
  ])('%s posts that user and finishes only their card', async (button, url, message) => {
    await show()
    global.fetch = jest.fn().mockResolvedValue(reply({ success: 1, message }))
    fireEvent.click(card('bob').getByRole('button', { name: button }))

    expect(await card('bob').findByText(message)).toBeInTheDocument()
    expect(card('bob').queryByRole('button')).toBeNull()
    expect(card('alice').getAllByRole('button')).toHaveLength(2)
    expect(screen.getByText('1 pending image')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [calledUrl, opts] = global.fetch.mock.calls[0]
    expect(calledUrl).toBe(url)
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ userId: 32 })
  })

  it('takes no second press while one is being sent', async () => {
    let answer
    await show([image(31, 'alice')])
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    fireEvent.click(screen.getByRole('button', { name: 'Approve' }))
    const busy = screen.getAllByRole('button', { name: 'Processing...' })
    expect(busy).toHaveLength(2)
    busy.forEach((b) => expect(b).toBeDisabled())
    answer(reply({ success: 1, message: 'Image approved' }))
    expect(await screen.findByText('Image approved')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'User not found' })), 'User not found'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to server']
  ])('shows %s, and trying again works', async (_, answer, text) => {
    await show([image(31, 'alice')])
    global.fetch = jest.fn(answer)
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByText(text)).toBeInTheDocument()

    global.fetch.mockImplementation(() => Promise.resolve(reply({ success: 1, message: 'Image removed' })))
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByText('Image removed')).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('shows a refusal to list them', async () => {
    global.fetch = jest.fn().mockResolvedValue(reply({ success: 0, error: 'Permission denied' }))
    render(<NewUserImages />)
    expect(await screen.findByText('Permission denied')).toBeInTheDocument()
  })
})
