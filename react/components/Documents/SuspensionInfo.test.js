import React from 'react'
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react'
import SuspensionInfo from './SuspensionInfo'
import fixture from '../../__fixtures__/pagestate/suspension_info.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('SuspensionInfo (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page gets the shared user object, which says `admin`, not `is_admin` (#4874)
describe('SuspensionInfo access', () => {
  const denied = /stumbled upon a page you can't access/
  it('lets admins in', () => {
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={{ node_id: 1, title: 'root', admin: true }} />)
    expect(screen.queryByText(denied)).toBeNull()
  })
  it('turns members away', () => {
    render(<SuspensionInfo data={fixture.contentData} e2={fixture} user={{ node_id: 2, title: 'member' }} />)
    expect(screen.getByText(denied)).toBeInTheDocument()
  })
})

// Lookups and changes go through /api/suspension (#4779). Its refusals are still 4xx,
// with the reason in `error` (docs/API.md)
describe('SuspensionInfo managing suspensions', () => {
  const chanop = { node_id: 3, title: 'op', chanop: true }
  const types = [
    { node_id: 501, title: 'chat', description: "Can't use the chatterbox" },
    { node_id: 502, title: 'room', description: "Can't create rooms" },
  ]
  const info = (suspended) => ({
    username: 'Some User',
    user_id: 77,
    available_types: types,
    suspensions: types.map((t) => {
      const on = suspended.includes(t.title)
      return {
        type: t.title, type_id: t.node_id, description: t.description, suspended: on ? 1 : 0,
        suspended_by: on ? 'root' : null, started: on ? '2025-11-29 12:34:56' : null,
      }
    }),
  })
  const answer = (body, status = 200) => () => Promise.resolve({ ok: status === 200, status, json: async () => body })
  const cutOff = () => Promise.reject(new Error('offline'))
  const server = (...answers) => {
    global.fetch = jest.fn()
    answers.forEach((a) => global.fetch.mockImplementationOnce(a))
  }
  const page = (user = chanop) => render(<SuspensionInfo data={fixture.contentData} user={user} />)
  const check = () => screen.getByRole('button', { name: 'Check info' })
  const lookUp = (name) => {
    fireEvent.change(screen.getByPlaceholderText('Username'), { target: { value: name } })
    fireEvent.click(check())
  }
  const cell = (type) => within(screen.getByText(`${type} suspension`).closest('td'))
  const posted = () => global.fetch.mock.calls.filter(([, o]) => o?.method === 'POST').map(([url, o]) => [url, JSON.parse(o.body)])

  // Look Some User up, then answer what follows
  const open = async (suspended, ...answers) => {
    server(answer(info(suspended)), ...answers)
    page()
    lookUp('some user')
    await screen.findByText('Some User')
  }

  afterEach(() => { delete global.fetch })

  it("shows a user's suspensions", async () => {
    await open(['chat'])
    expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/suspension/user/some%20user'])
    expect(cell('chat').getByText('root')).toBeInTheDocument()
    expect(cell('chat').getByText('on 11-29-2025 at 12:34:56')).toBeInTheDocument()
    expect(cell('chat').getByRole('button', { name: 'Unsuspend' })).toBeInTheDocument()
    expect(cell('room').getByText('No restriction')).toBeInTheDocument()
    expect(cell('room').getByRole('button', { name: 'Suspend' })).toBeInTheDocument()
    expect(screen.getByText("Can't create rooms")).toBeInTheDocument()
  })

  it('suspends, says so and looks the user up again', async () => {
    const message = 'Suspension imposed: Some User suspended from room'
    await open([], answer({ success: 1, message }), answer(info(['room'])))
    fireEvent.click(cell('room').getByRole('button', { name: 'Suspend' }))

    expect(await screen.findByText(message)).toBeInTheDocument()
    expect(await screen.findByRole('button', { name: 'Unsuspend' })).toBeInTheDocument()
    expect(posted()).toEqual([['/api/suspension/suspend', { username: 'Some User', sustype_id: 502 }]])
    expect(global.fetch.mock.calls[2][0]).toBe('/api/suspension/user/Some%20User')
    expect(cell('chat').getByRole('button', { name: 'Suspend' })).toBeInTheDocument()
  })

  it('unsuspends, says so and looks the user up again', async () => {
    const message = 'Suspension repealed: Some User unsuspended from chat'
    await open(['chat'], answer({ success: 1, message }), answer(info([])))
    fireEvent.click(cell('chat').getByRole('button', { name: 'Unsuspend' }))

    expect(await screen.findByText(message)).toBeInTheDocument()
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Unsuspend' })).toBeNull())
    expect(posted()).toEqual([['/api/suspension/unsuspend', { username: 'Some User', sustype_id: 501 }]])
  })

  it.each([
    ['Already suspended', 400, 'Suspend', []],
    ['Already suspended', 200, 'Suspend', []], // how it may come one day (#3768)
    ['Permission denied', 403, 'Suspend', []],
    ['Not suspended', 400, 'Unsuspend', ['chat']],
  ])('gives the reason a change is refused: %s', async (error, status, button, suspended) => {
    await open(suspended, answer({ error, message: 'More about it' }, status))
    fireEvent.click(cell('chat').getByRole('button', { name: button }))
    expect(await screen.findByText(/More about it/)).toBeInTheDocument() // the full sentence
    expect(global.fetch).toHaveBeenCalledTimes(2) // nothing changed, so no second lookup
    expect(cell('chat').getByRole('button', { name: button })).toBeEnabled()
  })

  it.each([
    ['suspending', [], 'Suspend', 'Unsuspend', ['chat']],
    ['unsuspending', ['chat'], 'Unsuspend', 'Suspend', []],
  ])('reports a network failure while %s and can try again', async (_, before, button, afterwards, after) => {
    await open(before, cutOff, answer({ success: 1, message: 'Done' }), answer(info(after)))
    fireEvent.click(cell('chat').getByRole('button', { name: button }))
    expect(await screen.findByText('Network error: offline')).toBeInTheDocument()
    fireEvent.click(cell('chat').getByRole('button', { name: button }))
    expect(await screen.findByText('Done')).toBeInTheDocument()
    await waitFor(() => expect(cell('chat').getByRole('button', { name: afterwards })).toBeInTheDocument())
    expect(posted()).toHaveLength(2)
  })

  it('gives the reason a lookup fails and drops the last user', async () => {
    await open([], answer({ error: 'User not found', message: "User 'nobody' does not exist" }, 404), cutOff)
    lookUp('nobody')
    expect(await screen.findByText(/User 'nobody' does not exist/)).toBeInTheDocument()
    expect(screen.queryByText('Some User')).toBeNull()
    fireEvent.click(check())
    expect(await screen.findByText('Network error: offline')).toBeInTheDocument()
    expect(check()).toBeEnabled()
  })

  it('takes a refused lookup with a 200 as a refusal too', async () => {
    await open([], answer({ success: 0, error: 'User not found' }))
    lookUp('nobody')
    expect(await screen.findByText(/User not found/)).toBeInTheDocument()
    expect(screen.queryByText('Some User')).toBeNull()
  })

  it("won't look up a blank name", () => {
    server()
    page()
    expect(check()).toBeDisabled()
    lookUp('   ')
    expect(global.fetch).not.toHaveBeenCalled()
  })

  describe('from a ?suspendee= link', () => {
    const { location } = window
    beforeEach(() => {
      Object.defineProperty(window, 'location', { value: { ...location, search: '?suspendee=Some%20User' }, writable: true, configurable: true })
    })
    afterEach(() => {
      Object.defineProperty(window, 'location', { value: location, writable: true, configurable: true })
    })

    it('looks the user up straight away', async () => {
      server(answer(info([])))
      page()
      expect(await screen.findByText('Some User')).toBeInTheDocument()
      expect(global.fetch.mock.calls.map(([url]) => url)).toEqual(['/api/suspension/user/Some%20User'])
      expect(screen.getByPlaceholderText('Username')).toHaveValue('Some User')
    })

    it('asks nothing for members', () => {
      server()
      page({ node_id: 2, title: 'member' })
      expect(global.fetch).not.toHaveBeenCalled()
      expect(screen.queryByRole('button')).toBeNull()
    })
  })
})
