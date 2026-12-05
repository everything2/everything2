import React from 'react'
import { render } from '@testing-library/react'
import Maintenance from './Maintenance'
import fixture from '../../__fixtures__/pagestate/maintenance.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Maintenance (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Maintenance data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Maintenance data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })

  // #4763: the nodetype it maintains is linked by name, with the id only as a fallback.
  it('names the nodetype it maintains', () => {
    const { container } = render(<Maintenance data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container.textContent).toContain(fixture.contentData.maintenance.maintain_nodetype_title)
    expect(container.textContent).not.toMatch(/Nodetype \d+/)
  })

  it('falls back to the id when the nodetype has no title', () => {
    const data = { ...fixture.contentData, maintenance: { ...fixture.contentData.maintenance, maintain_nodetype_title: null } }
    const { container } = render(<Maintenance data={data} e2={fixture} user={fixture.user || {}} />)
    expect(container.textContent).toContain(`Nodetype ${fixture.contentData.maintenance.maintain_nodetype}`)
  })
})
