import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import E2clientEdit from './E2clientEdit'
import fixture from '../../__fixtures__/pagestate/e2client_edit.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// captured as an authenticated (root) request -- this is an auth-gated view.
describe('E2clientEdit (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<E2clientEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<E2clientEdit data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// POST /api/e2clients/:id (Everything::API::e2clients::update).
describe('E2clientEdit saving', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const updated = reply({
    success: 1,
    message: 'E2client updated',
    node_id: 900,
    updated_fields: ['title', 'version', 'homeurl', 'dlurl', 'clientstr', 'doctext'],
  })
  const doctext = '<p>Reads [Coffee] and &#91;brackets&#93;</p>'
  const data = {
    type: 'e2client_edit',
    is_admin: 0,
    e2client: {
      node_id: 900,
      title: 'Old Client',
      version: '1.0',
      homeurl: 'https://example.com/',
      dlurl: 'https://example.com/get',
      clientstr: 'OldClient/1.0',
      doctext,
      author: { node_id: 5, title: 'dev' },
    },
  }
  const change = (from, to) => fireEvent.change(screen.getByDisplayValue(from), { target: { value: to } })
  const save = () => fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }))
  const toHtml = () => fireEvent.click(screen.getByTitle('Switch to raw HTML editing'))
  const htmlBox = () => screen.getByLabelText('Description content (HTML)')
  const savedText = 'E2client saved successfully!'

  beforeEach(() => {
    localStorage.removeItem('e2_editor_mode')
    global.fetch = jest.fn()
  })
  afterEach(() => {
    localStorage.removeItem('e2_editor_mode')
    delete global.fetch
  })

  it('sends every field, edited or not, with the description unharmed by the rich editor', async () => {
    global.fetch.mockResolvedValue(updated)
    render(<E2clientEdit data={data} />)
    change('Old Client', 'New Client')
    change('1.0', '2.0')
    change('https://example.com/', 'https://example.org/')
    change('https://example.com/get', 'https://example.org/get')
    change('OldClient/1.0', 'NewClient/2.0')
    save()

    expect(await screen.findByText(savedText)).toBeInTheDocument()
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/e2clients/900')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({
      title: 'New Client',
      version: '2.0',
      homeurl: 'https://example.org/',
      dlurl: 'https://example.org/get',
      clientstr: 'NewClient/2.0',
      doctext,
    })
  })

  it('remembers a switch to HTML editing and sends the HTML as typed', async () => {
    global.fetch.mockResolvedValueOnce(reply({ tiptap_editor_raw: 1 })).mockResolvedValueOnce(updated)
    render(<E2clientEdit data={data} />)
    toHtml()
    expect(global.fetch.mock.calls[0][0]).toBe('/api/preferences/set')
    expect(global.fetch.mock.calls[0][1].method).toBe('POST')
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ tiptap_editor_raw: 1 })
    expect(localStorage.getItem('e2_editor_mode')).toBe('html')
    expect(htmlBox()).toHaveValue(doctext)

    fireEvent.change(htmlBox(), { target: { value: '<b>Brand new</b>' } })
    save()
    await screen.findByText(savedText)
    expect(global.fetch.mock.calls[1][0]).toBe('/api/e2clients/900')
    expect(JSON.parse(global.fetch.mock.calls[1][1].body).doctext).toBe('<b>Brand new</b>')
  })

  it('opens in HTML editing when that was the last choice', () => {
    localStorage.setItem('e2_editor_mode', 'html')
    render(<E2clientEdit data={data} />)
    expect(htmlBox()).toHaveValue(doctext)
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('locks the button while it saves, and drops the message on the next edit', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<E2clientEdit data={data} />)
    save()
    expect(screen.getByRole('button', { name: 'Saving...' })).toBeDisabled()
    finish(updated)
    await screen.findByText(savedText)
    change('Old Client', 'Newer Client')
    expect(screen.queryByText(savedText)).toBeNull()
  })

  it.each([
    [
      "the server's reason after a refusal",
      () => Promise.resolve(reply({ success: 0, error: 'Home URL must be a web address (http:// or https://)' })),
      'Home URL must be a web address (http:// or https://)',
    ],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Network error: offline'],
  ])('shows %s, keeps the edits, and can be tried again', async (_, outcome, text) => {
    global.fetch.mockImplementationOnce(outcome).mockResolvedValueOnce(updated)
    render(<E2clientEdit data={data} />)
    change('https://example.com/', 'ftp://example.com/')
    save()
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.getByDisplayValue('ftp://example.com/')).toBeInTheDocument()

    await waitFor(() => expect(screen.getByRole('button', { name: 'Save Changes' })).toBeEnabled())
    save()
    expect(await screen.findByText(savedText)).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
})
