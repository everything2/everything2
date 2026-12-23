import React from 'react'
import { render, screen, fireEvent, within } from '@testing-library/react'
import NodeParameterEditor from './NodeParameterEditor'
import fixture from '../../__fixtures__/pagestate/node_parameter_editor.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('NodeParameterEditor (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<NodeParameterEditor data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<NodeParameterEditor data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('NodeParameterEditor editing', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const available = [
    { name: 'allow_ads', description: 'Show ads here' },
    { name: 'http_equiv', description: 'Extra header' }
  ]
  const data = {
    type: 'node_parameter_editor',
    node_id: 1,
    target_node: { node_id: 900, title: 'Soup', type: 'superdoc' },
    available_params: available,
    current_params: [{ name: 'http_equiv', value: 'old' }]
  }
  const setOk = reply({ success: 1, action: 'set', node_id: 900, param_name: 'allow_ads', param_value: 'yes' })
  const deleteOk = reply({ success: 1, action: 'deleted', node_id: 900, param_name: 'http_equiv' })
  // GET answers with the parameters the node has now; POSTs are answered in turn
  const serve = (current, ...post) => {
    global.fetch = jest.fn((url, opts) => {
      if (opts?.method !== 'POST') {
        return Promise.resolve(reply({
          success: 1,
          node: data.target_node,
          available_parameters: available.map((p) => ({ ...p, type: 'string' })),
          current_parameters: current
        }))
      }
      const next = post.shift()
      return next instanceof Error ? Promise.reject(next) : Promise.resolve(next)
    })
  }
  const show = () => render(<NodeParameterEditor data={data} />)
  const row = (name) => within(screen.getAllByRole('listitem').find((li) => li.textContent.startsWith(name)))
  const add = (name, value) => {
    if (value) fireEvent.change(row(name).getByRole('textbox'), { target: { value } })
    fireEvent.click(row(name).getByRole('button', { name: 'add' }))
  }

  afterEach(() => { delete global.fetch })

  it.each([
    ['someone who is not an admin', { error: 'This page is restricted to administrators.' }, 'This page is restricted to administrators.'],
    ['no node', { no_node: 1, message: 'No node to check the parameters for.' }, 'No node to check the parameters for.']
  ])('shows only the reason for %s', (_, page, text) => {
    render(<NodeParameterEditor data={{ type: 'node_parameter_editor', ...page }} />)
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(screen.queryByRole('button')).toBeNull()
    expect(screen.queryByRole('textbox')).toBeNull()
  })

  it('sets a parameter, then shows what the node has now', async () => {
    serve([{ name: 'allow_ads', value: 'yes' }, { name: 'http_equiv', value: 'old' }], setOk)
    show()
    expect(screen.queryByRole('row', { name: /^allow_ads/ })).toBeNull()
    add('allow_ads', 'yes')

    expect(await screen.findByRole('row', { name: 'allow_ads yes del' })).toBeInTheDocument()
    expect(screen.getByText("Parameter 'allow_ads' set successfully.")).toBeInTheDocument()
    expect(row('allow_ads').getByRole('textbox')).toHaveValue('')
    const [[url, opts], [refreshUrl]] = global.fetch.mock.calls
    expect(url).toBe('/api/node_parameter/set')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ node_id: 900, param_name: 'allow_ads', param_value: 'yes' })
    expect(refreshUrl).toBe('/api/node_parameter?node_id=900')
  })

  it('sends an empty value for a blank box, which the server allows', async () => {
    serve(data.current_params, setOk)
    show()
    add('allow_ads')
    await screen.findByText("Parameter 'allow_ads' set successfully.")
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ node_id: 900, param_name: 'allow_ads', param_value: '' })
  })

  it.each([
    ['a refusal', reply({ success: 0, error: "Parameter 'allow_ads' is not valid for node type 'superdoc'" }), "Parameter 'allow_ads' is not valid for node type 'superdoc'"],
    ['a network failure', new Error('offline'), 'Network error: offline']
  ])('shows %s when setting, keeps what was typed, and a retry works', async (_, answer, text) => {
    serve([{ name: 'allow_ads', value: 'yes' }], answer, setOk)
    show()
    add('allow_ads', 'yes')
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(row('allow_ads').getByRole('textbox')).toHaveValue('yes')
    expect(global.fetch).toHaveBeenCalledTimes(1)
    add('allow_ads')
    expect(await screen.findByRole('row', { name: 'allow_ads yes del' })).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('deletes a parameter and takes it off the list', async () => {
    serve([], deleteOk)
    show()
    fireEvent.click(screen.getByRole('button', { name: 'del' }))
    expect(await screen.findByText('No node parameters')).toBeInTheDocument()
    expect(screen.getByText("Parameter 'http_equiv' deleted.")).toBeInTheDocument()
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/node_parameter/delete')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({ node_id: 900, param_name: 'http_equiv' })
  })

  it.each([
    ['a refusal', reply({ success: 0, error: 'No such node: 900' }), 'No such node: 900'],
    ['a network failure', new Error('offline'), 'Network error: offline']
  ])('shows %s when deleting, keeps the parameter, and a retry works', async (_, answer, text) => {
    serve([], answer, deleteOk)
    show()
    fireEvent.click(screen.getByRole('button', { name: 'del' }))
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.getByRole('row', { name: 'http_equiv old del' })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'del' }))
    expect(await screen.findByText('No node parameters')).toBeInTheDocument()
  })
})
