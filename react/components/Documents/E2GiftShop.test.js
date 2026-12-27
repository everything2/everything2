import React from 'react'
import { fireEvent, screen, waitFor, showPage } from '../../test-utils'
import E2GiftShop from './E2GiftShop'

// What GET /api/giftshop/status answers a well-off member
const shop = (over) => ({
  success: 1, level: 12, gp: 1000, gpOptOut: false, starCost: 25,
  votesLeft: 10, coolsLeft: 3, easterEggs: 3, tokens: 0,
  canBuyChing: false, chingCooldownMinutes: 60, topicSuspended: false, lastTopicChange: null,
  ...over,
})
const show = (over, user = {}) => showPage(<E2GiftShop user={user} />, '/api/giftshop/status', shop(over))

describe('E2GiftShop opening', () => {
  afterEach(() => { delete global.fetch })

  it('says what a star costs at their level, and what they have', async () => {
    const { container } = await show({ level: 3, starCost: 65, gp: 80, easterEggs: 1, tokens: 2 })
    expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/giftshop/status'])
    expect(container.textContent).toContain('For Level 3 users, Stars currently cost 65 GP.')
    expect(container.textContent).toContain('You currently have 80 GP, 1 easter egg, and 2 tokens.')
  })

  it('says why when it cannot open', async () => {
    const { container } = await showPage(<E2GiftShop />, '/api/giftshop/status', { success: 0, error: 'You must be logged in to view the gift shop.' })
    expect(container.textContent).toBe('You must be logged in to view the gift shop.')
  })
})

describe('E2GiftShop editor gating', () => {
  it('shows the editor-only "free for editors" topic note when user.editor is true', async () => {
    const { container } = await show({}, { editor: true })
    expect(container.textContent).toContain('free for editors')
  })
  it('hides the editor-only topic note when user.editor is false', async () => {
    const { container } = await show({}, { editor: false })
    expect(container.textContent).not.toContain('free for editors')
  })
  it('does not crash when user is undefined', async () => {
    const { container } = await show({}, undefined)
    expect(container).toBeTruthy()
  })
})

// Spending the last one (#4867): the section switches to its "none left" view, and the
// confirmation has to come with it instead of vanishing with the form.
describe('E2GiftShop: spending your last one keeps the confirmation', () => {
  const reply = (body) => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1, ...body }) })
  }
  const section = (title) => screen.getByRole('heading', { name: title }).closest('.giftshop-section')

  afterEach(() => { delete global.fetch })

  it('buy votes: spending the last GP shows what you bought', async () => {
    await show({ gp: 1, starCost: 999 })
    reply({ message: 'You purchased 1 vote.', newGP: 0, votesLeft: 11 })
    const s = section('The Gift of Votes')
    fireEvent.change(s.querySelector('input[type="number"]'), { target: { value: '1' } })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Votes' }))
    await waitFor(() => expect(section('The Gift of Votes').textContent).toContain('You purchased 1 vote. You now have 11 votes in total.'))
    expect(section('The Gift of Votes').textContent).toContain('You do not have enough GP to buy votes')
  })

  it('give votes: giving the last vote shows who got it', async () => {
    await show({ votesLeft: 1 })
    reply({ message: '1 vote given to someone.', votesLeft: 0 })
    const s = section('Give Votes')
    fireEvent.change(s.querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.change(s.querySelector('input[type="number"]'), { target: { value: '1' } })
    fireEvent.click(screen.getByRole('button', { name: 'Give Votes!' }))
    await waitFor(() => expect(section('Give Votes').textContent).toContain('1 vote given to someone.'))
    expect(section('Give Votes').textContent).toContain("you don't have any votes to give away")
  })

  it('give a C!: giving the last C! shows who got it', async () => {
    await show({ coolsLeft: 1 })
    reply({ message: 'A C! has been given to someone.', coolsLeft: 0 })
    fireEvent.change(section('The Gift of Ching').querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.click(screen.getByRole('button', { name: 'Give C!' }))
    await waitFor(() => expect(section('The Gift of Ching').textContent).toContain('A C! has been given to someone.'))
    expect(section('The Gift of Ching').textContent).toContain("you don't have a C! to give away")
  })

  it('buy eggs: spending down to under one egg\'s cost shows the purchase and says "1 egg"', async () => {
    await show({ gp: 30, starCost: 999, easterEggs: 0 })
    reply({ message: 'You purchased 1 easter egg.', newGP: 5, easterEggs: 1 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Easter Egg' }))
    await waitFor(() => expect(section('The Gift of Eggs').textContent).toContain('You purchased 1 easter egg. You now have 1 egg.'))
    expect(section('The Gift of Eggs').textContent).toContain('You do not have enough GP to buy an easter egg')
  })

  it('give eggs: giving the last egg shows who got it', async () => {
    await show({ easterEggs: 1 })
    reply({ message: 'An easter egg has been given to someone.', easterEggs: 0 })
    fireEvent.change(section('Give Eggs').querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.click(screen.getByRole('button', { name: 'Egg them!' }))
    await waitFor(() => expect(section('Give Eggs').textContent).toContain('An easter egg has been given to someone.'))
    expect(section('Give Eggs').textContent).toContain("you don't have any eggs to give away")
  })

  it('says "1 C!" and "2 eggs" in the counts', async () => {
    await show({ canBuyChing: true, coolsLeft: 0, chingCooldownMinutes: 0 })
    reply({ message: 'You purchased a C!', newGP: 900, coolsLeft: 1 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Ching!' }))
    await waitFor(() => expect(section('Buy C!').textContent).toContain('You purchased a C! You now have 1 C!.'))

    reply({ message: 'You purchased 1 easter egg.', newGP: 875, easterEggs: 2 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Easter Egg' }))
    await waitFor(() => expect(section('The Gift of Eggs').textContent).toContain('You now have 2 eggs.'))
  })
})

describe('E2GiftShop last topic change', () => {
  const change = async (lastTopicChange) => (await show({ gp: 5, tokens: 1, lastTopicChange })).container.textContent
  it('says when and what, brackets included (#4781)', async () => {
    expect(await change({ time: '2026-12-01 10:00:00', details: "someone changed room topic to '[hello] there'" }))
      .toContain("Last topic change: At 2026-12-01 10:00:00, someone changed room topic to '[hello] there'")
  })
  it('says it as it was typed, not with the codes it was saved with (#5026)', async () => {
    expect(await change({ time: '2026-12-01 10:00:00', details: "someone changed room topic to 'I &lt;3 noding'" })).toContain("'I <3 noding'")
  })
  it('says nothing before the first one', async () => {
    expect(await change(null)).not.toContain('Last topic change')
  })
})
