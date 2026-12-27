import React from 'react'
import { screen, fireEvent, waitFor } from '@testing-library/react'
import StyleDefacer from './StyleDefacer'
import { showPage } from '../../test-utils'

it('shows why not', async () => {
  await showPage(<StyleDefacer />, '/api/customstyle', { success: 0, error: 'Login required' })
  expect(screen.getByText('Login required')).toHaveClass('error-message')
})

// customstyle now persists via /api/preferences/set (was a render-time setVars
// from a ?vandalism POST param, #4416); the textarea no longer carries a form name.
describe('StyleDefacer save -> /api/preferences/set (#4416)', () => {
  let post
  const show = async (answer) => {
    post = jest.fn().mockResolvedValue(answer)
    return showPage(<StyleDefacer />, '/api/customstyle', { success: 1, customstyle: 'a { color: red; }' }, post)
  }
  afterEach(() => { delete global.fetch })

  it('the textarea no longer POSTs as a page param (no name="vandalism", no legacy form action)', async () => {
    const { container } = await show()
    expect(container.querySelector('textarea')).toHaveValue('a { color: red; }')
    expect(container.querySelector('textarea[name="vandalism"]')).toBeNull()
    expect(container.querySelector('form').getAttribute('action')).toBeNull()
  })

  it('submitting POSTs customstyle to /api/preferences/set and shows success', async () => {
    const { container, getByText } = await show({ ok: true, json: async () => ({}) })
    fireEvent.change(container.querySelector('textarea'), { target: { value: 'body { background: #111; }' } })
    fireEvent.submit(container.querySelector('form'))
    await waitFor(() =>
      expect(post).toHaveBeenCalledWith('/api/preferences/set', expect.objectContaining({ method: 'POST' }))
    )
    expect(JSON.parse(post.mock.calls[0][1].body)).toEqual({ customstyle: 'body { background: #111; }' })
    await waitFor(() => expect(getByText(/have been saved/i)).toBeInTheDocument())
  })

  it('shows the length-cap error when the API rejects (non-ok / guest 401)', async () => {
    const { container, getByText } = await show({ ok: false, status: 401, json: async () => ({}) })
    fireEvent.submit(container.querySelector('form'))
    await waitFor(() => expect(getByText(/too long/i)).toBeInTheDocument())
  })

  it('treats a 200 + {success:0} reject (over-cap CSS) as a failure, not a save', async () => {
    // Contract: /api/preferences/set returns HTTP 200 with {success:0} on an over-cap value
    // (response-code recut). The component must show the error, NOT the success banner.
    const { container, getByText, queryByText } = await show({ ok: true, json: async () => ({ success: 0, error: 'too long' }) })
    fireEvent.submit(container.querySelector('form'))
    await waitFor(() => expect(getByText(/could not be saved/i)).toBeInTheDocument())
    expect(queryByText(/have been saved/i)).toBeNull()
  })
})
