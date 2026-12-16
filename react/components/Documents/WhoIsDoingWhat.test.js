import React from 'react'
import { render } from '@testing-library/react'
import WhoIsDoingWhat from './WhoIsDoingWhat'
import fixture from '../../__fixtures__/pagestate/who_is_doing_what.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('WhoIsDoingWhat (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<WhoIsDoingWhat data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('denied message draws the viewer name from the user prop, not contentData (#4399)', () => {
    const data = { access_denied: 1 }
    const { container } = render(
      <WhoIsDoingWhat data={data} e2={{}} user={{ title: 'CuriousGeorge' }} />
    )
    expect(container.textContent).toContain('CuriousGeorge')
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<WhoIsDoingWhat data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// "2 categorys" / "1 nodes" (#4875)
describe('WhoIsDoingWhat summary wording', () => {
  const node = (id, type) => ({ node_id: id, title: `n${id}`, type, author: 'a', author_id: 9, createtime: '2026-12-01 10:00:00' })
  it('pluralises node types and the node count properly', () => {
    const nodes = [node(1, 'category'), node(2, 'category'), node(3, 'writeup'), node(4, 'writeup'), node(5, 'e2node')]
    const { container } = render(<WhoIsDoingWhat data={{ type: 'who_is_doing_what', nodes, days: 2, node_count: 5 }} user={{ title: 'root' }} />)
    const text = container.querySelector('.who-is-doing-what__summary').textContent
    expect(text).toContain('2 categories')
    expect(text).toContain('2 writeups')
    expect(text).toContain('1 e2node')
    expect(text).not.toContain('categorys')
  })
  it('says "1 node" for one', () => {
    const { container } = render(<WhoIsDoingWhat data={{ type: 'who_is_doing_what', nodes: [node(1, 'writeup')], days: 1, node_count: 1 }} user={{ title: 'root' }} />)
    expect(container.querySelector('.who-is-doing-what__summary').textContent).toMatch(/^1 node created in the last 1 day/)
  })
})
