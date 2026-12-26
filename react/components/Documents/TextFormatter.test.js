import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import TextFormatter from './TextFormatter'
import fixture from '../../__fixtures__/pagestate/text_formatter.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('TextFormatter (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<TextFormatter data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<TextFormatter data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page gets the shared user object, which says `developer`/`admin` (#4874)
describe('TextFormatter developer note', () => {
  const note = /this is from \[Magical Text Formatter\]/
  it('is shown to developers', () => {
    render(<TextFormatter data={fixture.contentData} e2={fixture} user={{ node_id: 1, title: 'dev', developer: true }} />)
    expect(screen.getByText(note)).toBeInTheDocument()
  })
  it('is shown to admins', () => {
    render(<TextFormatter data={fixture.contentData} e2={fixture} user={{ node_id: 1, title: 'root', admin: true }} />)
    expect(screen.getByText(note)).toBeInTheDocument()
  })
  it('is not shown to members', () => {
    render(<TextFormatter data={fixture.contentData} e2={fixture} user={{ node_id: 2, title: 'member' }} />)
    expect(screen.queryByText(note)).toBeNull()
  })
})

describe('TextFormatter quotes', () => {
  it('straightens curly quotes into the same kind', () => {
    const { container } = render(<TextFormatter data={fixture.contentData} e2={fixture} user={{ node_id: 2, title: 'member' }} />)
    const box = container.querySelector('textarea')
    fireEvent.change(box, { target: { value: '\u201CDon\u2019t,\u201D she said, \u2018please\u2019' } })
    fireEvent.click(container.querySelector('.text-formatter__btn--primary'))
    expect(box.value).toContain(`"Don't," she said, 'please'`)
  })
})
