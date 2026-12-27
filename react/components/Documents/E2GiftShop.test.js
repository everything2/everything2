import React from 'react'
import { render } from '@testing-library/react'
import E2GiftShop from './E2GiftShop'
import fixture from '../../__fixtures__/pagestate/e2_gift_shop.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('E2GiftShop (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<E2GiftShop data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<E2GiftShop data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Editor gating via the global `user` prop (#4390 contentData dedup):
// `isEditor` is no longer carried in contentData; it is read from user.editor.
describe('E2GiftShop editor gating (user prop)', () => {
  it('shows the editor-only "free for editors" topic note when user.editor is true', () => {
    const { container } = render(
      <E2GiftShop data={fixture.contentData} user={{ editor: true }} />
    )
    expect(container.textContent).toContain('free for editors')
  })
  it('hides the editor-only topic note when user.editor is false', () => {
    const { container } = render(
      <E2GiftShop data={fixture.contentData} user={{ editor: false }} />
    )
    expect(container.textContent).not.toContain('free for editors')
  })
  it('does not crash when user is undefined', () => {
    const { container } = render(
      <E2GiftShop data={fixture.contentData} user={undefined} />
    )
    expect(container).toBeTruthy()
  })
})

// Spending the last one (#4867): the section switches to its "none left" view, and the
// confirmation has to come with it instead of vanishing with the form.
describe('E2GiftShop: spending your last one keeps the confirmation', () => {
  const { fireEvent, screen, waitFor } = require('@testing-library/react')

  const shop = (over) => ({
    giftShop: {
      userLevel: 12, gp: 1000, gpOptOut: false, starCost: 25,
      votesLeft: 10, coolsLeft: 3, easterEggs: 3, tokens: 0,
      canBuyChing: false, chingCooldownMinutes: 60, topicSuspended: false,
      ...over,
    },
  })
  const reply = (body) => {
    global.fetch = jest.fn().mockResolvedValue({ ok: true, json: async () => ({ success: 1, ...body }) })
  }
  const section = (title) => screen.getByRole('heading', { name: title }).closest('.giftshop-section')

  afterEach(() => { delete global.fetch })

  it('buy votes: spending the last GP shows what you bought', async () => {
    render(<E2GiftShop data={shop({ gp: 1, starCost: 999 })} user={{}} />)
    reply({ message: 'You purchased 1 vote.', newGP: 0, votesLeft: 11 })
    const s = section('The Gift of Votes')
    fireEvent.change(s.querySelector('input[type="number"]'), { target: { value: '1' } })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Votes' }))
    await waitFor(() => expect(section('The Gift of Votes').textContent).toContain('You purchased 1 vote. You now have 11 votes in total.'))
    expect(section('The Gift of Votes').textContent).toContain('You do not have enough GP to buy votes')
  })

  it('give votes: giving the last vote shows who got it', async () => {
    render(<E2GiftShop data={shop({ votesLeft: 1 })} user={{}} />)
    reply({ message: '1 vote given to someone.', votesLeft: 0 })
    const s = section('Give Votes')
    fireEvent.change(s.querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.change(s.querySelector('input[type="number"]'), { target: { value: '1' } })
    fireEvent.click(screen.getByRole('button', { name: 'Give Votes!' }))
    await waitFor(() => expect(section('Give Votes').textContent).toContain('1 vote given to someone.'))
    expect(section('Give Votes').textContent).toContain("you don't have any votes to give away")
  })

  it('give a C!: giving the last C! shows who got it', async () => {
    render(<E2GiftShop data={shop({ coolsLeft: 1 })} user={{}} />)
    reply({ message: 'A C! has been given to someone.', coolsLeft: 0 })
    fireEvent.change(section('The Gift of Ching').querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.click(screen.getByRole('button', { name: 'Give C!' }))
    await waitFor(() => expect(section('The Gift of Ching').textContent).toContain('A C! has been given to someone.'))
    expect(section('The Gift of Ching').textContent).toContain("you don't have a C! to give away")
  })

  it('buy eggs: spending down to under one egg\'s cost shows the purchase and says "1 egg"', async () => {
    render(<E2GiftShop data={shop({ gp: 30, starCost: 999, easterEggs: 0 })} user={{}} />)
    reply({ message: 'You purchased 1 easter egg.', newGP: 5, easterEggs: 1 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Easter Egg' }))
    await waitFor(() => expect(section('The Gift of Eggs').textContent).toContain('You purchased 1 easter egg. You now have 1 egg.'))
    expect(section('The Gift of Eggs').textContent).toContain('You do not have enough GP to buy an easter egg')
  })

  it('give eggs: giving the last egg shows who got it', async () => {
    render(<E2GiftShop data={shop({ easterEggs: 1 })} user={{}} />)
    reply({ message: 'An easter egg has been given to someone.', easterEggs: 0 })
    fireEvent.change(section('Give Eggs').querySelector('input[type="text"]'), { target: { value: 'someone' } })
    fireEvent.click(screen.getByRole('button', { name: 'Egg them!' }))
    await waitFor(() => expect(section('Give Eggs').textContent).toContain('An easter egg has been given to someone.'))
    expect(section('Give Eggs').textContent).toContain("you don't have any eggs to give away")
  })

  it('says "1 C!" and "2 eggs" in the counts', async () => {
    render(<E2GiftShop data={shop({ canBuyChing: true, coolsLeft: 0, chingCooldownMinutes: 0 })} user={{}} />)
    reply({ message: 'You purchased a C!', newGP: 900, coolsLeft: 1 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Ching!' }))
    await waitFor(() => expect(section('Buy C!').textContent).toContain('You purchased a C! You now have 1 C!.'))

    reply({ message: 'You purchased 1 easter egg.', newGP: 875, easterEggs: 2 })
    fireEvent.click(screen.getByRole('button', { name: 'Buy Easter Egg' }))
    await waitFor(() => expect(section('The Gift of Eggs').textContent).toContain('You now have 2 eggs.'))
  })
})

describe('E2GiftShop last topic change', () => {
  const change = (lastTopicChange) =>
    render(<E2GiftShop data={{ giftShop: { userLevel: 12, gp: 5, tokens: 1, lastTopicChange } }} user={{}} />).container.textContent
  it('says when and what, brackets included (#4781)', () => {
    expect(change({ time: '2026-12-01 10:00:00', details: "someone changed room topic to '[hello] there'" }))
      .toContain("Last topic change: At 2026-12-01 10:00:00, someone changed room topic to '[hello] there'")
  })
  it('says it as it was typed, not with the codes it was saved with (#5026)', () => {
    expect(change({ time: '2026-12-01 10:00:00', details: "someone changed room topic to 'I &lt;3 noding'" })).toContain("'I <3 noding'")
  })
  it('says nothing before the first one', () => {
    expect(change(null)).not.toContain('Last topic change')
  })
})
