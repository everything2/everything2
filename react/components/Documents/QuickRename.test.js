import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import QuickRename from './QuickRename'
import fixture from '../../__fixtures__/pagestate/quick_rename.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('QuickRename (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<QuickRename data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<QuickRename data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('QuickRename renaming', () => {
  const reply = (body) => ({ ok: true, json: async () => body })
  const show = () => render(<QuickRename data={fixture.contentData} />)
  const from = (i) => screen.getAllByPlaceholderText('e.g. Teh Quick Brown Fox')[i]
  const to = (i) => screen.getAllByPlaceholderText('e.g. The Quick Brown Fox')[i]
  const fill = (i, a, b) => {
    fireEvent.change(from(i), { target: { value: a } })
    fireEvent.change(to(i), { target: { value: b } })
  }
  const go = () => fireEvent.click(screen.getByRole('button', { name: 'Rename All' }))
  const renamed = reply({
    success: 1,
    results: [{ from: 'teh cat', to: 'the cat', status: 'renamed', message: 'Renamed and repaired', nodeId: 5 }],
    counts: { renamed: 1 }
  })

  afterEach(() => { delete global.fetch })

  it('has as many rows as the page allows', () => {
    show()
    expect(screen.getAllByRole('textbox')).toHaveLength(20)
    expect(screen.getByText('Fill in rows above')).toBeInTheDocument()
  })

  it('sends only the filled rows, reports each, and clears the ones that worked', async () => {
    global.fetch = jest.fn().mockResolvedValue(reply({
      success: 1,
      results: [
        { from: 'teh cat', to: 'the cat', status: 'renamed', message: 'Renamed and repaired', nodeId: 5 },
        { from: 'dgo', to: 'dog', status: 'target_exists', message: 'Target e2node already exists: dog', targetNodeId: 6 },
        { from: 'nope', to: 'yes', status: 'not_found', message: 'No such e2node: nope' }
      ],
      counts: { renamed: 1, target_exists: 1, not_found: 1 }
    }))
    show()
    fill(0, 'teh cat', 'the cat')
    fill(2, 'dgo', 'dog')
    fill(4, 'nope', 'yes')
    fill(5, 'half a row', '') // not sent, so not counted
    expect(screen.getByText('3 rows to process')).toBeInTheDocument()
    go()

    expect(await screen.findByText('Results: 1 renamed, 1 not found, 1 target exists, 0 no change')).toBeInTheDocument()
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual([
      'teh cat → the cat: Renamed and repaired',
      'dgo → dog: Target e2node already exists: dog',
      'nope → yes: No such e2node: nope'
    ])
    expect([from(0), to(0), from(2), to(2), from(4), to(4)].map((i) => i.value)).toEqual(['', '', 'dgo', 'dog', 'nope', 'yes'])

    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/e2nodes/bulk-rename')
    expect(opts.method).toBe('POST')
    expect(JSON.parse(opts.body)).toEqual({
      renames: [{ from: 'teh cat', to: 'the cat' }, { from: 'dgo', to: 'dog' }, { from: 'nope', to: 'yes' }]
    })
  })

  it('clears a row typed with stray spaces, which the server trims', async () => {
    global.fetch = jest.fn().mockResolvedValue(renamed)
    show()
    fill(1, ' teh cat', 'the cat ')
    go()
    await screen.findByText(/^Results: 1 renamed/)
    expect(from(1)).toHaveValue('')
    expect(to(1)).toHaveValue('')
  })

  it('sends nothing when no row is complete', () => {
    global.fetch = jest.fn()
    show()
    go()
    expect(screen.getByText('No rename operations specified. Fill in at least one row.')).toBeInTheDocument()
    fireEvent.change(from(0), { target: { value: 'only one side' } })
    go()
    expect(screen.getByText('No rename operations specified. Fill in at least one row.')).toBeInTheDocument()
    expect(from(0)).toHaveValue('only one side')
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('clears a row whose new title was tidied', async () => {
    global.fetch = jest.fn().mockResolvedValue(reply({
      success: 1,
      results: [{ from: 'teh cat', to: 'the cat', typed: 'the  [cat]', status: 'renamed', message: 'Renamed', nodeId: 5 }],
      counts: { renamed: 1 }
    }))
    show()
    fill(0, 'teh cat', ' the  [cat]')
    go()
    expect(await screen.findByText(/^Results: 1 renamed/)).toBeInTheDocument()
    expect(from(0)).toHaveValue('')
  })

  it('locks the form while the renames run', async () => {
    let answer
    global.fetch = jest.fn(() => new Promise((resolve) => { answer = resolve }))
    show()
    fill(0, 'teh cat', 'the cat')
    go()
    expect(screen.getByRole('button', { name: 'Processing...' })).toBeDisabled()
    expect(from(0)).toBeDisabled()
    answer(renamed)
    expect(await screen.findByText(/^Results: 1 renamed/)).toBeInTheDocument()
    expect(from(0)).toBeEnabled()
  })

  it.each([
    ['a refusal', () => Promise.resolve(reply({ success: 0, error: 'Permission denied' })), 'Permission denied'],
    ['a network failure', () => Promise.reject(new Error('offline')), 'An error occurred: offline']
  ])('shows %s, keeps the rows, and trying again works', async (_, answer, text) => {
    global.fetch = jest.fn().mockImplementationOnce(answer).mockResolvedValue(renamed)
    show()
    fill(0, 'teh cat', 'the cat')
    go()
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(from(0)).toHaveValue('teh cat')
    go()
    expect(await screen.findByText(/^Results: 1 renamed/)).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })
})
