import React from 'react'
import { render } from '@testing-library/react'
import WelcomeToEverything from './WelcomeToEverything'
import fixture from '../../__fixtures__/pagestate/welcome_to_everything.json'

// "Fixtures that match": render the Document view against the REAL, normalized
// /api/pagestate payload (captured by tools/capture-pagestate-fixtures.sh), so the
// component is exercised against the exact contract the server now emits --
// correctly-typed, integer node_ids (#4152/#4108). A component that relied on the old
// string types would fail here. This is the template for the component-by-component
// coverage: import the matching fixture, render, assert it mounts + keys are stable.
describe('WelcomeToEverything (against the real normalized pagestate fixture)', () => {
  it('renders the welcome view from the captured payload', () => {
    const { container } = render(
      <WelcomeToEverything data={fixture.contentData} e2={fixture} />
    )
    expect(container.textContent).toMatch(/collection of user-submitted writings/i)
  })

  it('pins the #4152 contract: the fixture has integer node_ids, never strings', () => {
    const blob = JSON.stringify(fixture)
    expect(blob.match(/"node_id":"\d/g)).toBeNull()            // no string ids
    expect((blob.match(/"node_id":\d/g) || []).length).toBeGreaterThan(0) // real ints present
  })

  it('renders node-keyed lists with no React "key" warnings (int keys are stable)', () => {
    const errors = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errors.push(a.join(' ')))
    render(<WelcomeToEverything data={fixture.contentData} e2={fixture} />)
    spy.mockRestore()
    const keyWarnings = errors.filter((e) => /unique "key"|each child in a list/i.test(e))
    expect(keyWarnings).toEqual([])
  })
})

describe('WelcomeToEverything layout (#4891)', () => {
  const base = {
    daylogs: [{ title: 'December 15, 2026', display: 'Day logs for December 15, 2026' }],
    coolnodes: [{ node_id: 11, title: 'good poetry' }],
    staffpicks: [{ node_id: 12, title: 'tomato' }],
    news: []
  }
  const cotc = [{ node_id: 21, parent: { node_id: 20, title: 'Toronto' }, author: { node_id: 5, title: 'someone' }, type: 'place', content: 'A city.' }]

  it('puts Cream of the Cool in the wide column beside the link-card rail', () => {
    const { container } = render(<WelcomeToEverything data={{ ...base, creamofthecool: cotc }} e2={{}} />)
    const layout = container.querySelector('.welcome-layout')
    expect(layout.classList.contains('welcome-layout--rail-only')).toBe(false)
    expect(layout.querySelector('.welcome-feature #cotc').textContent).toContain('Toronto')
    expect([...layout.querySelectorAll('.welcome-rail .welcome-card-header')].map((h) => h.textContent))
      .toEqual(['Logs', 'Cool User Picks!', 'Staff Picks'])
  })

  it('lets the rail span the page when there is no Cream of the Cool', () => {
    const { container } = render(<WelcomeToEverything data={{ ...base, creamofthecool: [] }} e2={{}} />)
    expect(container.querySelector('.welcome-layout--rail-only')).toBeTruthy()
    expect(container.querySelector('.welcome-feature')).toBeNull()
  })

  it('skips empty lists and keeps Staff Picks from guests', () => {
    const { container } = render(
      <WelcomeToEverything data={{ ...base, daylogs: [] }} user={{ guest: true }} e2={{}} />
    )
    expect([...container.querySelectorAll('.welcome-card-header')].map((h) => h.textContent))
      .toEqual(['Cool User Picks!'])
  })

  it('links each card to its archive', () => {
    const { container } = render(<WelcomeToEverything data={base} e2={{}} />)
    const more = [...container.querySelectorAll('.welcome-more-link a')].map((a) => a.getAttribute('href'))
    expect(more).toEqual(['/title/Cool%20Archive', '/title/Page%20of%20Cool'])
  })
})
