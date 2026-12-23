import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import TheNodeshellHopper from './TheNodeshellHopper'
import fixture from '../../__fixtures__/pagestate/the_nodeshell_hopper.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('TheNodeshellHopper (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<TheNodeshellHopper data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<TheNodeshellHopper data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// Deleting goes to POST /api/nodeshells/delete (#4779)
describe('TheNodeshellHopper deleting', () => {
  const answer = (body) => Promise.resolve({ ok: true, status: 200, json: async () => body })
  const box = () => screen.getByPlaceholderText('Enter nodeshell titles, one per line...')
  const button = () => screen.getByRole('button', { name: 'Whack em all!' })
  const whack = (titles) => {
    fireEvent.change(box(), { target: { value: titles } })
    fireEvent.click(button())
  }
  const deleted = (title) => ({ title, node_id: 11, status: 'deleted', message: 'Deleted successfully' })

  beforeEach(() => { render(<TheNodeshellHopper data={fixture.contentData} />) })
  afterEach(() => { delete global.fetch })

  it('sends one title per line, without blanks, and reports on each', async () => {
    global.fetch = jest.fn(() => answer({
      success: 1,
      results: [
        deleted('shell one'),
        deleted('shell two'),
        { title: 'nowhere', status: 'not_found', message: "Doesn't exist as an e2node" },
        { title: 'full', node_id: 12, status: 'not_empty', message: 'Has writeups - cannot delete' },
        { title: 'firm', node_id: 13, status: 'has_firmlink', message: 'Part of a firmlink - cannot delete' },
        { title: 'stuck', node_id: 14, status: 'error', message: 'Failed to delete' },
      ],
      counts: { deleted: 2, not_found: 1, not_empty: 1, has_firmlink: 1, error: 1 },
    }))
    whack('shell one\n  shell two  \n\nnowhere\nfull\r\nfirm\nstuck\n')

    const summary = (await screen.findByRole('heading', { name: 'Results Summary' })).parentElement
    expect(global.fetch).toHaveBeenCalledTimes(1)
    const [url, options] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/nodeshells/delete')
    expect(options.method).toBe('POST')
    expect(JSON.parse(options.body)).toEqual({ nodeshells: ['shell one', 'shell two', 'nowhere', 'full', 'firm', 'stuck'] })

    expect([...summary.querySelectorAll('li')].map((li) => li.textContent)).toEqual([
      '2 nodeshells deleted',
      '1 not found',
      '1 had writeups (not deleted)',
      '1 had firmlinks (not deleted)',
      '1 failed with errors',
    ])
    const line = (title) => screen.getByText(title).parentElement
    expect(line('shell one')).toHaveTextContent('shell one - [DELETED] Deleted successfully')
    expect(line('nowhere')).toHaveTextContent("nowhere - [NOT FOUND] Doesn't exist as an e2node")
    expect(line('full')).toHaveTextContent('full - [HAS WRITEUPS] Has writeups - cannot delete')
    expect(line('firm')).toHaveTextContent('firm - [HAS FIRMLINK] Part of a firmlink - cannot delete')
    expect(line('stuck')).toHaveTextContent('stuck - [ERROR] Failed to delete')
    expect(box()).toHaveValue('')
  })

  it('leaves out of the summary what did not happen', async () => {
    global.fetch = jest.fn(() => answer({ success: 1, results: [deleted('shell one')], counts: { deleted: 1 } }))
    whack('shell one')
    const summary = (await screen.findByRole('heading', { name: 'Results Summary' })).parentElement
    expect([...summary.querySelectorAll('li')].map((li) => li.textContent)).toEqual(['1 nodeshell deleted'])
  })

  it("shows the server's reason and keeps the list", async () => {
    global.fetch = jest.fn(() => answer({ success: 0, error: 'Permission denied' }))
    whack('shell one')
    expect(await screen.findByText('Permission denied')).toBeInTheDocument()
    expect(screen.queryByText('Results Summary')).toBeNull()
    expect(box()).toHaveValue('shell one')
  })

  it('reports a network failure and can try again', async () => {
    global.fetch = jest.fn()
      .mockReturnValueOnce(Promise.reject(new Error('offline')))
      .mockReturnValueOnce(answer({ success: 1, results: [deleted('shell one')], counts: { deleted: 1 } }))
    whack('shell one')
    expect(screen.getByRole('button', { name: 'Processing...' })).toBeDisabled()
    expect(await screen.findByText('Failed to connect to the server')).toBeInTheDocument()
    fireEvent.click(button())
    expect(await screen.findByText('Results Summary')).toBeInTheDocument()
    expect(screen.queryByText('Failed to connect to the server')).toBeNull()
  })

  it("won't send an empty list", () => {
    global.fetch = jest.fn()
    expect(button()).toBeDisabled()
    whack('  \n \n')
    expect(button()).toBeDisabled()
    expect(global.fetch).not.toHaveBeenCalled()
  })
})
