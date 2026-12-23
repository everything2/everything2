import React from 'react'
import { render, fireEvent, waitFor } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import RenunciationChainsaw from './RenunciationChainsaw'
// #4414: transfer + generate-nodelist drive the renunciation API; the result is
// held in client state (was a POST form that reparented inside the controller).
describe('RenunciationChainsaw — transfer/generate via API (#4414)', () => {
  const base = { user: { editor: true }, e2: { node: { node_id: 555 } } }

  it('renders the form (Generate nodelist + Do It), no legacy POST action/hidden input', () => {
    const { container, getByText, getByRole } = render(<RenunciationChainsaw {...base} />)
    expect(getByText('Generate nodelist')).toBeInTheDocument()
    expect(getByRole('button', { name: /do it/i })).toBeInTheDocument()
    expect(container.querySelector('form').getAttribute('action')).toBeNull()
    expect(container.querySelector('input[name="node_id"]')).toBeNull()
  })

  it('Generate nodelist POSTs to /api/renunciation/nodes and fills the textarea', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, generated_list: { user_id: 1, user_title: 'alice', nodes: [{ node_id: 10, title: 'Foo' }, { node_id: 11, title: 'Bar' }] } }),
    })
    try {
      const { getByText, getAllByRole, container } = render(<RenunciationChainsaw {...base} />)
      fireEvent.change(getAllByRole('textbox')[0], { target: { value: 'alice' } }) // from-user
      fireEvent.click(getByText('Generate nodelist'))
      await waitFor(() => expect(global.fetch).toHaveBeenCalledWith('/api/renunciation/nodes', expect.objectContaining({ method: 'POST' })))
      await waitFor(() => expect(container.querySelector('textarea').value).toBe('Foo\nBar'))
    } finally { delete global.fetch }
  })

  it('Do It POSTs to /api/renunciation/transfer, shows the result, and back resets to the form', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ success: 1, processed: 1, from_user: { id: 1, title: 'alice' }, to_user: { id: 2, title: 'bob' }, reparented: [{ node_id: 42, title: 'Foo' }], nonexistent: [], no_writeup: [], bad_owner: [], bad_type: [] }),
    })
    try {
      const { container, getByRole, getAllByRole } = render(<RenunciationChainsaw {...base} />)
      const tb = getAllByRole('textbox') // [from, to, namelist]
      fireEvent.change(tb[0], { target: { value: 'alice' } })
      fireEvent.change(tb[1], { target: { value: 'bob' } })
      fireEvent.change(tb[2], { target: { value: 'Foo' } })
      fireEvent.click(getByRole('button', { name: /do it/i }))
      await waitFor(() => expect(global.fetch).toHaveBeenCalledWith('/api/renunciation/transfer', expect.objectContaining({ method: 'POST' })))
      await waitFor(() => expect(container.textContent).toMatch(/1 writeups re-ownered/))
      const body = JSON.parse(global.fetch.mock.calls.find((c) => c[0].includes('transfer'))[1].body)
      expect(body).toMatchObject({ user_from: 'alice', user_to: 'bob', namelist: 'Foo' })
      // back resets to the form
      fireEvent.click(getByRole('button', { name: /^back$/i }))
      expect(getByRole('button', { name: /do it/i })).toBeInTheDocument()
    } finally { delete global.fetch }
  })
})

// ?wu_id=, the link from the writeup admin modal
describe('RenunciationChainsaw opened for a writeup', () => {
  const boxes = (container) => [...container.querySelectorAll('input[type="text"], textarea')].map((box) => box.value)
  afterEach(() => { delete global.fetch; openAt() })

  it("fills in the writeup's author and e2node", async () => {
    openAt('?wu_id=42')
    const fetch = mockApi({ '/api/renunciation': { success: 1, user: 'alice', node: 'Foo' } })
    const { container } = render(<RenunciationChainsaw user={{ editor: true }} e2={{}} />)
    await waitFor(() => expect(boxes(container)).toEqual(['alice', '', 'Foo']))
    expect(fetch.mock.calls[0][0]).toBe('/api/renunciation?wu_id=42')
  })

  it('stays empty for something else', async () => {
    openAt('?wu_id=43')
    const fetch = mockApi({ '/api/renunciation': { success: 0, error: 'Not a writeup' } })
    const { container } = render(<RenunciationChainsaw user={{ editor: true }} e2={{}} />)
    await waitFor(() => expect(fetch).toHaveBeenCalled())
    await new Promise((done) => setTimeout(done))
    expect(boxes(container)).toEqual(['', '', ''])
  })

  it('is for editors', () => {
    openAt('?wu_id=42')
    const fetch = mockApi()
    const { container } = render(<RenunciationChainsaw user={{}} e2={{}} />)
    expect(container.textContent).toBe('This page is restricted to editors.')
    expect(fetch).not.toHaveBeenCalled()
  })
})
