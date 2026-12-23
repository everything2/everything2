import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import RecalculateXp from './RecalculateXp'
import fixture from '../../__fixtures__/pagestate/recalculate_xp.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('RecalculateXp (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<RecalculateXp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<RecalculateXp data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
  it('admin lookup box shows for admins, hides for non-admins, no crash when user undefined (#4390)', () => {
    const adminGate = 'Admin: Look up another user'

    const { container: adminC } = render(
      <RecalculateXp data={fixture.contentData} e2={fixture} user={{ admin: true }} />
    )
    expect(adminC.textContent).toContain(adminGate)

    const { container: plainC } = render(
      <RecalculateXp data={fixture.contentData} e2={fixture} user={{ admin: false }} />
    )
    expect(plainC.textContent).not.toContain(adminGate)

    const { container: noUserC } = render(
      <RecalculateXp data={fixture.contentData} e2={fixture} user={undefined} />
    )
    expect(noUserC.textContent).not.toContain(adminGate)
  })
})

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
    gpBonus: 350,
    writeupBonus: 5,
    coolBonus: 20
  }
  const show = (o = {}, user = { admin: false }) =>
    render(<RecalculateXp data={{ type: 'recalculate_xp', recalculateXp: { ...mine, ...o } }} user={user} />)
  const button = () => screen.getByRole('button', { name: 'Recalculate!' })
  const agree = () => fireEvent.click(screen.getByRole('checkbox', { name: /recalculating my stats is permanent/ }))
  const done = reply({ success: 1, message: 'Recalculation complete!', newXP: 150, newGP: 360, gpBonus: 350 })

  afterEach(() => { delete global.fetch })

  it('shows the numbers and the bonus on offer', () => {
    show()
    expect(screen.getByRole('row', { name: 'Current XP: 500' })).toBeInTheDocument()
    expect(screen.getByRole('row', { name: 'Recalculated XP: 150' })).toBeInTheDocument()
    expect(screen.getByText('350 GP!')).toBeInTheDocument()
  })

  it('gives an ineligible member the reason and no button', () => {
    show({ canRecalculate: false, ineligibleReason: 'You already did.' })
    expect(screen.getByText('You already did.')).toBeInTheDocument()
    expect(screen.queryByRole('checkbox')).toBeNull()
    expect(screen.queryByRole('button')).toBeNull()
  })

  it('sends nothing until the member agrees it is permanent', () => {
    global.fetch = jest.fn()
    show()
    expect(button()).toBeDisabled()
    fireEvent.click(button())
    agree()
    expect(button()).toBeEnabled()
    agree() // untick
    expect(button()).toBeDisabled()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('posts the confirmation and shows the new totals', async () => {
    global.fetch = jest.fn().mockResolvedValue(done)
    const { container } = show()
    agree()
    fireEvent.click(button())
    expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
    expect(container).toHaveTextContent('You now have 150 XP and 360 GP (including a bonus of 350 GP).')
    expect(screen.queryByRole('button')).toBeNull()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/xp/recalculate')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ confirmed: true })
  })

  it('leaves GP out when there was no bonus', async () => {
    global.fetch = jest.fn().mockResolvedValue(reply({ success: 1, message: 'Recalculation complete!', newXP: 600, newGP: 10, gpBonus: 0 }))
    const { container } = show({ recalculatedXP: 600, gpBonus: 0 })
    expect(screen.queryByText(/Recalculation Bonus/)).toBeNull()
    agree()
    fireEvent.click(button())
    await screen.findByText('Recalculation complete!')
    expect(container).toHaveTextContent('You now have 600 XP.')
    expect(container).not.toHaveTextContent('bonus')
  })

  it('takes no second press while it runs', async () => {
    let answer
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    show()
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
    global.fetch = jest.fn().mockImplementationOnce(answer).mockResolvedValue(done)
    show()
    agree()
    fireEvent.click(button())
    expect(await screen.findByText(text)).toBeInTheDocument()
    fireEvent.click(button())
    expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
  })

  describe('an admin looking someone up', () => {
    const admin = { admin: true }
    const { writeupBonus, coolBonus, ...stats } = mine
    const theirs = { success: 1, ...stats, username: 'Alice', currentXP: 900 }
    const lookUp = (name) => {
      fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: name } })
      fireEvent.click(screen.getByRole('button', { name: 'Look Up' }))
    }

    it('needs a name', () => {
      global.fetch = jest.fn()
      show({}, admin)
      expect(screen.getByRole('button', { name: 'Look Up' })).toBeDisabled()
      fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: '  ' } })
      expect(screen.getByRole('button', { name: 'Look Up' })).toBeDisabled()
      expect(global.fetch).not.toHaveBeenCalled()
    })

    it('shows their numbers, then recalculates them by name', async () => {
      global.fetch = jest.fn().mockResolvedValueOnce(reply(theirs)).mockResolvedValueOnce(done)
      show({}, admin)
      lookUp(' alice ')
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.getByRole('row', { name: 'Current XP: 900' })).toBeInTheDocument()
      expect(global.fetch.mock.calls[0][0]).toBe('/api/xp/stats')
      expect(global.fetch.mock.calls[0][1].method).toBe('POST')
      expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ username: 'alice' })

      agree()
      fireEvent.click(button())
      expect(await screen.findByText('Recalculation complete!')).toBeInTheDocument()
      expect(global.fetch.mock.calls[1][0]).toBe('/api/xp/recalculate')
      expect(JSON.parse(global.fetch.mock.calls[1][1].body)).toEqual({ confirmed: true, username: 'Alice' })
      expect(screen.getByText(/^Alice now has/)).toBeInTheDocument()
    })

    it('asks again whether it is permanent once someone else is shown', async () => {
      global.fetch = jest.fn().mockResolvedValue(reply(theirs))
      show({}, admin)
      agree()
      expect(button()).toBeEnabled()
      lookUp('alice')
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.getByRole('checkbox', { name: /is permanent/ })).not.toBeChecked()
      expect(button()).toBeDisabled()
    })

    it("offers no button when they aren't eligible", async () => {
      global.fetch = jest.fn().mockResolvedValue(reply({ ...theirs, canRecalculate: false, ineligibleReason: 'Already recalculated' }))
      show({}, admin)
      lookUp('alice')
      expect(await screen.findByText('Already recalculated')).toBeInTheDocument()
      expect(screen.queryByRole('button', { name: 'Recalculate!' })).toBeNull()
    })

    it.each([
      ['a refusal', () => Promise.resolve(reply({ success: 0, error: "User 'nobody' not found" })), "User 'nobody' not found"],
      ['a network failure', () => Promise.reject(new Error('offline')), 'Failed to connect to the server']
    ])('shows %s, and looking up again works', async (_, answer, text) => {
      global.fetch = jest.fn().mockImplementationOnce(answer).mockResolvedValue(reply(theirs))
      show({}, admin)
      lookUp('nobody')
      expect(await screen.findByText(text)).toBeInTheDocument()
      fireEvent.click(screen.getByRole('button', { name: 'Look Up' }))
      expect(await screen.findByText('User: Alice')).toBeInTheDocument()
      expect(screen.queryByText(text)).toBeNull()
    })
  })
})
