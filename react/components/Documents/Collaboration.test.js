import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import Collaboration from './Collaboration'
import fixture from '../../__fixtures__/pagestate/collaboration.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// captured from a seeded collaboration node (tools/seeds.pl) as an authenticated request.
describe('Collaboration (collaboration real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Collaboration data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Collaboration data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('deleting a collaboration', () => {
  const { collaboration } = fixture.contentData
  const page = (admin) => (
    <Collaboration data={{ ...fixture.contentData, can_access: true, can_edit: true }} user={{ ...fixture.user, admin }} />
  )
  const openAndConfirm = () => {
    fireEvent.click(screen.getByRole('button', { name: 'delete' }))
    fireEvent.click(screen.getByRole('button', { name: 'Delete' }))
  }
  afterEach(() => { delete global.fetch })

  it('is offered to admins only', () => {
    const { rerender } = render(page(false))
    expect(screen.queryByRole('button', { name: 'delete' })).toBeNull()
    rerender(page(true))
    expect(screen.getByRole('button', { name: 'delete' })).toBeInTheDocument()
  })

  it('asks first, and sends nothing when cancelled', () => {
    global.fetch = jest.fn()
    render(page(true))
    fireEvent.click(screen.getByRole('button', { name: 'delete' }))
    expect(screen.getByText(/Do you really want to delete/)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it.each([
    ['a refusal', async () => ({ ok: true, json: async () => ({ success: 0, error: 'This collaboration cannot be deleted' }) }), /cannot be deleted/],
    ['a dropped connection', async () => { throw new Error('offline') }, /could not be deleted/]
  ])('says why after %s, and can be tried again', async (_what, answer, message) => {
    global.fetch = jest.fn(answer)
    render(page(true))
    openAndConfirm()
    expect(await screen.findByText(message)).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledWith(
      `/api/collaborations/${collaboration.node_id}/action/delete`, expect.objectContaining({ method: 'POST' }))
    await waitFor(() => expect(screen.getByRole('button', { name: 'Delete' })).toBeEnabled())
  })
})

describe('Collaboration unlocking', () => {
  const locked = {
    ...fixture.contentData,
    can_access: 1, can_edit: 1, is_locked: 1, is_locked_by_me: 1,
    lockedby: { node_id: 1, title: 'someone' }
  }
  const unlock = (reply) => {
    global.fetch = jest.fn(reply)
    render(<Collaboration data={locked} user={fixture.user} />)
    fireEvent.click(screen.getByRole('button', { name: 'unlock' }))
  }
  afterEach(() => { delete global.fetch })

  it('unlocks through the API and says so', async () => {
    unlock(() => Promise.resolve({ ok: true, json: () => Promise.resolve({ success: 1 }) }))
    expect(await screen.findByText('Document unlocked.')).toBeInTheDocument()
    expect(screen.queryByText('Locked by you')).toBeNull()
    expect(screen.queryByRole('button', { name: 'unlock' })).toBeNull()
    expect(global.fetch).toHaveBeenCalledWith(
      `/api/collaborations/${locked.collaboration.node_id}/action/unlock`,
      expect.objectContaining({ method: 'POST' })
    )
  })

  it.each([
    ['a refusal', () => Promise.resolve({ ok: true, json: () => Promise.resolve({ success: 0, error: 'Permission denied' }) }), 'Permission denied'],
    ['a failed request', () => Promise.reject(new Error('offline')), 'Network error: offline']
  ])('shows %s and stays locked', async (_name, reply, message) => {
    unlock(reply)
    expect(await screen.findByText(message)).toBeInTheDocument()
    expect(screen.getByText('Locked by you')).toBeInTheDocument()
  })
})
