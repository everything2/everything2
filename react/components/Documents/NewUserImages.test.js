import React from 'react'
import { render, screen, fireEvent, within } from '@testing-library/react'
import NewUserImages from './NewUserImages'
import fixture from '../../__fixtures__/pagestate/new_user_images.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('NewUserImages (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<NewUserImages data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<NewUserImages data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('NewUserImages reviewing', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const image = (id, userName) => ({ id, userId: id, userName, imageUrl: `/images/${id}.jpg`, timestamp: '2026-12-01 10:00:00' })
  const show = (images = [image(31, 'alice'), image(32, 'bob')]) =>
    render(<NewUserImages data={{ newUserImages: { images, count: images.length } }} />)
  const card = (name) => within(screen.getByRole('link', { name }).parentElement.parentElement)

  afterEach(() => { delete global.fetch })

  it('shows who posted each image', () => {
    show()
    expect(screen.getByText('2 pending images')).toBeInTheDocument()
    expect(screen.getByRole('img', { name: "alice's avatar" })).toHaveAttribute('src', '/images/31.jpg')
    expect(screen.getByRole('link', { name: 'bob' })).toHaveAttribute('href', '/user/bob')
  })

  it('has nothing to press when nothing is pending', () => {
    show([])
    expect(screen.getByText('No pending user images to review.')).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it.each([
    ['Approve', '/api/userimages/approve', 'Image approved'],
    ['Remove', '/api/userimages/delete', 'Image removed']
  ])('%s posts that user and finishes only their card', async (button, url, message) => {
    global.fetch = jest.fn().mockResolvedValue(reply({ success: 1, message }))
    show()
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
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    show([image(31, 'alice')])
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
    global.fetch = jest.fn(answer)
    show([image(31, 'alice')])
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByText(text)).toBeInTheDocument()

    global.fetch.mockImplementation(() => Promise.resolve(reply({ success: 1, message: 'Image removed' })))
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }))
    expect(await screen.findByText('Image removed')).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
})
