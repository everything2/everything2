import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import CostumeRemover from './CostumeRemover'
import fixture from '../../__fixtures__/pagestate/costume_remover.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('CostumeRemover (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<CostumeRemover data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<CostumeRemover data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// One POST /api/costumes/remove per name (Everything::API::costumes::remove_costume).
describe('CostumeRemover removal', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const undressed = (username, oldCostume) =>
    reply({ success: 1, message: `Removed costume "${oldCostume}" from ${username}`, username, oldCostume })
  const boxes = () => screen.getAllByPlaceholderText('Enter username')
  const type = (i, value) => fireEvent.change(boxes()[i], { target: { value } })
  const button = () => screen.getByRole('button', { name: 'Remove Costumes' })
  const bodies = () => global.fetch.mock.calls.map(([, opts]) => JSON.parse(opts.body))

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('sends one request per name filled in, reports each, and clears the form', async () => {
    global.fetch
      .mockResolvedValueOnce(undressed('alice', 'Rude Ghost'))
      .mockResolvedValueOnce(undressed('bob', 'Ruder Ghost'))
    render(<CostumeRemover data={{ type: 'costume_remover' }} />)
    type(0, ' alice ')
    type(1, '   ')
    type(3, 'bob')
    fireEvent.click(button())

    expect(await screen.findByText('Removed costume "Rude Ghost" from alice')).toBeInTheDocument()
    expect(screen.getByText('Removed costume "Ruder Ghost" from bob')).toBeInTheDocument()
    global.fetch.mock.calls.forEach(([url, opts]) => {
      expect(url).toBe('/api/costumes/remove')
      expect(opts.method).toBe('POST')
    })
    expect(bodies()).toEqual([{ username: 'alice' }, { username: 'bob' }])
    boxes().forEach((box) => expect(box).toHaveValue(''))
  })

  it('sends nothing when no name is given', () => {
    render(<CostumeRemover data={{}} />)
    type(0, '   ')
    fireEvent.click(button())
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('locks the form while it works', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<CostumeRemover data={{}} />)
    type(0, 'alice')
    fireEvent.click(button())
    expect(screen.getByRole('button', { name: 'Processing...' })).toBeDisabled()
    boxes().forEach((box) => expect(box).toBeDisabled())
    finish(undressed('alice', 'Ghost'))
    await waitFor(() => expect(button()).toBeEnabled())
  })

  it("shows the server's reason and keeps the name", async () => {
    global.fetch.mockResolvedValue(reply({ success: 0, error: "User 'alice' is not wearing a costume" }))
    render(<CostumeRemover data={{}} />)
    type(0, 'alice')
    fireEvent.click(button())
    expect(await screen.findByText("User 'alice' is not wearing a costume")).toBeInTheDocument()
    expect(boxes()[0]).toHaveValue('alice')
    expect(button()).toBeEnabled()
  })

  it('carries on to the next name after a refusal', async () => {
    global.fetch
      .mockResolvedValueOnce(reply({ success: 0, error: "User 'ghost' not found" }))
      .mockResolvedValueOnce(undressed('bob', 'Pumpkin'))
    render(<CostumeRemover data={{}} />)
    type(0, 'ghost')
    type(1, 'bob')
    fireEvent.click(button())
    expect(await screen.findByText("User 'ghost' not found")).toBeInTheDocument()
    expect(screen.getByText('Removed costume "Pumpkin" from bob')).toBeInTheDocument()
    // only the one still to do is left in the form
    expect(boxes().map((box) => box.value)).toEqual(['ghost', '', '', '', ''])
  })

  it('reports a network failure and works on the next try', async () => {
    global.fetch.mockRejectedValueOnce(new Error('offline')).mockResolvedValueOnce(undressed('alice', 'Ghost'))
    render(<CostumeRemover data={{}} />)
    type(0, 'alice')
    fireEvent.click(button())
    expect(await screen.findByText('Failed to connect to server for alice')).toBeInTheDocument()

    fireEvent.click(button())
    expect(await screen.findByText('Removed costume "Ghost" from alice')).toBeInTheDocument()
    expect(screen.queryByText(/failed to connect/i)).toBeNull()
  })
})
