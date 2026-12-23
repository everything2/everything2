import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import TheCostumeShop from './TheCostumeShop'
import fixture from '../../__fixtures__/pagestate/the_costume_shop.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('TheCostumeShop (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<TheCostumeShop data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<TheCostumeShop data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// #4390: viewer identity (admin, gp) reads from the global `user` prop, NOT from page
// contentData (which used to re-emit isAdmin/userGP -- the same bytes shipped twice).
describe('TheCostumeShop — viewer identity from the user prop (#4390)', () => {
  const openShop = {
    isHalloween: true, costumeCost: 0, currentCostume: '', hasCostume: false, canAfford: true,
  }

  it('gates the admin note on user.admin and prints user.gp (not contentData)', () => {
    const { container, rerender } = render(
      <TheCostumeShop data={{ costumeShop: openShop }} user={{ admin: true, gp: 42 }} />
    )
    expect(container.textContent).toMatch(/you are an administrator/i)  // user.admin -> note shown
    expect(container.textContent).toContain('Your GP: 42')              // user.gp, not data.userGP

    rerender(<TheCostumeShop data={{ costumeShop: openShop }} user={{ admin: false, gp: 42 }} />)
    expect(container.textContent).not.toMatch(/you are an administrator/i)  // non-admin -> hidden
    expect(container.textContent).toContain('Your GP: 42')
  })

  it('treats a missing user prop as non-admin, GP 0 (no crash)', () => {
    const cantAfford = { ...openShop, costumeCost: 30, canAfford: false }
    const { container } = render(<TheCostumeShop data={{ costumeShop: cantAfford }} user={undefined} />)
    expect(container.textContent).toContain('Your GP: 0')
    expect(container.textContent).not.toMatch(/you are an administrator/i)
  })
})

// Costume Remover is an editor page (#4874): editors are pointed at it too
describe('TheCostumeShop editor note', () => {
  const openShop = { isHalloween: true, costumeCost: 30, hasCostume: false, canAfford: true }
  it('points editors at the Costume Remover', () => {
    const { container } = render(<TheCostumeShop data={{ costumeShop: openShop }} user={{ editor: true, gp: 5 }} />)
    expect(container.textContent).toMatch(/As an editor, you can remove abusive costumes/)
    expect(container.querySelector('a[href="/title/Costume Remover"]')).not.toBeNull()
  })
  it('shows admins only the admin note', () => {
    const { container } = render(<TheCostumeShop data={{ costumeShop: openShop }} user={{ admin: true, editor: true, gp: 5 }} />)
    expect(container.textContent).not.toMatch(/As an editor/)
    expect(container.textContent).toMatch(/you are an administrator/i)
  })
  it('shows members neither', () => {
    const { container } = render(<TheCostumeShop data={{ costumeShop: openShop }} user={{ gp: 5 }} />)
    expect(container.querySelector('a[href="/title/Costume Remover"]')).toBeNull()
  })
})

// Buying goes to POST /api/costumes/buy (#4779)
describe('TheCostumeShop buying', () => {
  const openShop = { isHalloween: true, costumeCost: 30, currentCostume: '', hasCostume: false, canAfford: true }
  const page = (o = {}) => render(<TheCostumeShop data={{ costumeShop: { ...openShop, ...o } }} user={{ gp: 100 }} />)
  const answer = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
  const field = () => screen.getByPlaceholderText('Enter your costume name...')
  const button = () => screen.getByRole('button', { name: 'Dress Me Up' })
  const buy = (name) => {
    fireEvent.change(field(), { target: { value: name } })
    fireEvent.click(button())
  }

  afterEach(() => { delete global.fetch })

  it('sends the trimmed name and shows the new costume', async () => {
    global.fetch = jest.fn(() => answer({ success: 1, message: 'You\'re now dressed as "Ghost"!', newCostume: 'Ghost', newGP: 70 }))
    page({ currentCostume: 'Pirate', hasCostume: true })
    expect(screen.getByText('Pirate')).toBeInTheDocument()
    buy('  <Ghost>  ')

    expect(await screen.findByText('You\'re now dressed as "Ghost"!')).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, options] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/costumes/buy')
    expect(options.method).toBe('POST')
    expect(JSON.parse(options.body)).toEqual({ costume: '<Ghost>' })
    expect(screen.getByText('Ghost')).toBeInTheDocument() // the server's cleaned-up name
    expect(screen.queryByText('Pirate')).toBeNull()
    expect(screen.getByText(/Your GP: 70/)).toBeInTheDocument()
    expect(field()).toHaveValue('')
  })

  it("shows the shop's reason for refusing and keeps the name", async () => {
    const reason = 'That costume is also a username! Please try another option.'
    global.fetch = jest.fn(() => answer({ success: 0, error: reason }))
    page()
    buy('root')
    expect(await screen.findByText(reason)).toBeInTheDocument()
    expect(field()).toHaveValue('root')
    expect(button()).toBeEnabled()
    expect(screen.queryByText(/Current costume/)).toBeNull()
  })

  it('reports a network failure and can try again', async () => {
    global.fetch = jest.fn()
      .mockReturnValueOnce(Promise.reject(new Error('offline')))
      .mockReturnValueOnce(answer({ success: 1, message: 'You\'re now dressed as "Ghost"!', newCostume: 'Ghost', newGP: 70 }))
    page()
    buy('Ghost')
    expect(screen.getByRole('button', { name: 'Dressing...' })).toBeDisabled()
    expect(await screen.findByText('Failed to connect to the server')).toBeInTheDocument()
    fireEvent.click(button())
    expect(await screen.findByText('You\'re now dressed as "Ghost"!')).toBeInTheDocument()
    expect(screen.queryByText('Failed to connect to the server')).toBeNull()
  })

  it("won't send a blank name", () => {
    global.fetch = jest.fn()
    page()
    expect(button()).toBeDisabled()
    buy('   ')
    expect(button()).toBeDisabled()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it.each([
    ['closed', { isHalloween: false }, /shop's closed/],
    ['too dear', { canAfford: false }, /a costume don't come free/],
    ['too dear to change', { canAfford: false, hasCostume: true, currentCostume: 'Pirate' }, /Wanna change it\? Bring me back/],
  ])('has no form when the shop is %s', (_, shop, message) => {
    page(shop)
    expect(screen.getByText(message)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
    expect(screen.queryByRole('textbox')).toBeNull()
  })
})
