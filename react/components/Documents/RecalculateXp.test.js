import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import { mockPage } from '../../test-utils'
import RecalculateXp from './RecalculateXp'

const post = jest.fn()

beforeEach(() => post.mockReset())
afterEach(() => { delete global.fetch })

describe('RecalculateXp recalculating', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const mine = {
    username: 'oldtimer',
    canRecalculate: true,
    ineligibleReason: '',
    currentXP: 500,
    writeupCount: 10,
    upvotesReceived: 40,
    coolsReceived: 3,
    recalculatedXP: 150,
    gpBonus: 350
  }
  const show = async (o = {}, user = { admin: false }) => {
    mockPage('/api/xp/stats', { success: 1, ...mine, ...o }, post)
    const view = render(<RecalculateXp user={user} />)
    await waitFor(() => expect(screen.queryByText('Loading...')).toBeNull())
    return view
  }
  const button = () => screen.getByRole('button', { name: 'Recalculate!' })
  const agree = () => fireEvent.click(screen.getByRole('checkbox', { name: /recalculating my stats is permanent/ }))
  const done = reply({ success: 1, message: 'Recalculation complete!', newXP: 150, newGP: 360, gpBonus: 350 })

  it('shows the numbers and the bonus on offer', async () => {
    await show()
    expect(screen.getByRole('row', { name: 'Current XP: 500' })).toBeInTheDocument()
    expect(screen.getByRole('row', { name: 'Recalculated XP: 150' })).toBeInTheDocument()
    expect(screen.getByText('350 GP!')).toBeInTheDocument()
  })

  it.each([
    ['joined_later', 'User joined after October 29, 2008', /^Not Eligible: This service is only needed by and available to users who joined E2 prior to October 29, 2008\. Your XP was earned under the present system\.$/],
    ['already_done', 'Already recalculated', /^Not Eligible: Our records show that you have already recalculated your XP\. You are only allowed to recalculate your XP once\.$/],
  ])('gives an ineligible member (%s) the reason and no button', async (ineligibleState, ineligibleReason, text) => {
    await show({ canRecalculate: false, ineligibleReason, ineligibleState })
    expect(screen.getByText('Not Eligible:').parentElement).toHaveTextContent(text)
    expect(screen.queryByRole('checkbox')).toBeNull()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('shows the tool and an admin their look-up while the numbers load, and any refusal', async () => {
    global.fetch = jest.fn(() => new Promise(() => {}))
    const { unmount } = render(<RecalculateXp user={{ admin: true }} />)
    expect(screen.getByText(/Conversion is permanent/)).toBeInTheDocument()
    expect(screen.getByText('Loading...')).toBeInTheDocument()
    expect(screen.getByText('Admin: Look up another user')).toBeInTheDocument()
    unmount()

    await show({ success: 0, error: 'You must be logged in' })
    expect(screen.getByText('You must be logged in')).toBeInTheDocument()
    expect(screen.queryByText('Admin: Look up another user')).toBeNull()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('sends nothing until the member agrees it is permanent', async () => {
    await show()
    expect(button()).toBeDisabled()
    fireEvent.click(button())
    agree()
    expect(button()).toBeEnabled()
    agree() // untick
    expect(button()).toBeDisabled()
    expect(post).not.toHaveBeenCalled()
  })

  it('posts the confirmation and shows the new totals', async () => {
    post.mockResolvedValue(done)
    const { container } = await show()
    agree()
    fireEvent.click(button())
    expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
    expect(container).toHaveTextContent('You now have 150 XP and 360 GP (including a bonus of 350 GP).')
    expect(screen.queryByRole('button')).toBeNull()
    expect(post).toHaveBeenCalledTimes(1)
    const [url, opts] = post.mock.calls[0]
    expect(url).toBe('/api/xp/recalculate')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ confirmed: true })
  })

  it('leaves GP out when there was no bonus', async () => {
    post.mockResolvedValue(reply({ success: 1, message: 'Recalculation complete!', newXP: 600, newGP: 10, gpBonus: 0 }))
    const { container } = await show({ recalculatedXP: 600, gpBonus: 0 })
    expect(screen.queryByText(/Recalculation Bonus/)).toBeNull()
    agree()
    fireEvent.click(button())
    await screen.findByText('Recalculation complete!')
    expect(container).toHaveTextContent('You now have 600 XP.')
    expect(container).not.toHaveTextContent('bonus')
  })

  it('takes no second press while it runs', async () => {
    let answer
    post.mockImplementation(() => new Promise((resolve) => { answer = resolve }))
    await show()
    agree()
    fireEvent.click(button())
    expect(screen.getByRole('button', { name: 'Recalculating...' })).toBeDisabled()
    answer(done)
    expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'You have already recalculated your XP' })), 'You have already recalculated your XP'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to the server']
  ])('shows %s, and trying again works', async (_, answer, text) => {
    post.mockImplementationOnce(answer).mockResolvedValue(done)
    await show()
    agree()
    fireEvent.click(button())
    expect(await screen.findByText(text)).toBeInTheDocument()
    fireEvent.click(button())
    expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
  })

  describe('an admin looking someone up', () => {
    const admin = { admin: true }
    const theirs = { success: 1, ...mine, username: 'Alice', currentXP: 900 }
    const lookUp = (name) => {
      fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: name } })
      fireEvent.click(screen.getByRole('button', { name: 'Look Up' }))
    }

    it('needs a name', async () => {
      await show({}, admin)
      expect(screen.getByRole('button', { name: 'Look Up' })).toBeDisabled()
      fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: '  ' } })
      expect(screen.getByRole('button', { name: 'Look Up' })).toBeDisabled()
      expect(post).not.toHaveBeenCalled()
    })

    it('shows their numbers, then recalculates them by name', async () => {
      post.mockResolvedValueOnce(reply(theirs)).mockResolvedValueOnce(done)
      await show({}, admin)
      lookUp(' alice ')
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.getByRole('row', { name: 'Current XP: 900' })).toBeInTheDocument()
      expect(post.mock.calls[0][0]).toBe('/api/xp/stats')
      expect(post.mock.calls[0][1].method).toBe('POST')
      expect(JSON.parse(post.mock.calls[0][1].body)).toEqual({ username: 'alice' })

      agree()
      fireEvent.click(button())
      expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
      expect(post.mock.calls[1][0]).toBe('/api/xp/recalculate')
      expect(JSON.parse(post.mock.calls[1][1].body)).toEqual({ confirmed: true, username: 'Alice' })
      expect(screen.getByText(/^Alice now has/)).toBeInTheDocument()
    })

    it('asks again whether it is permanent once someone else is shown', async () => {
      post.mockResolvedValue(reply(theirs))
      await show({}, admin)
      agree()
      expect(button()).toBeEnabled()
      lookUp('alice')
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.getByRole('checkbox', { name: /is permanent/ })).not.toBeChecked()
      expect(button()).toBeDisabled()
    })

    it("offers no button when they aren't eligible", async () => {
      post.mockResolvedValue(reply({ ...theirs, canRecalculate: false, ineligibleReason: 'Already recalculated', ineligibleState: 'already_done' }))
      await show({}, admin)
      lookUp('alice')
      expect(await screen.findByText('Already recalculated')).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'Recalculate!' })).toBeNull()
    })

    it.each([
      ['a refusal', () => Promise.resolve(reply({ success: 0, error: "User 'nobody' not found" })), "User 'nobody' not found"],
      ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to the server']
    ])('shows %s, and looking up again works', async (_, answer, text) => {
      post.mockImplementationOnce(answer).mockResolvedValue(reply(theirs))
      await show({}, admin)
      lookUp('nobody')
      expect(await screen.findByText(text)).toBeInTheDocument()
      fireEvent.click(screen.getByRole('button', { name: 'Look Up' }))
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.queryByText(text)).toBeNull()
    })
  })
})
