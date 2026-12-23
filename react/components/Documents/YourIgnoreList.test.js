import React from 'react'
import { render, screen } from '@testing-library/react'
import YourIgnoreList from './YourIgnoreList'
import fixture from '../../__fixtures__/pagestate/your_ignore_list.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
// YourIgnoreList renders LinkNode, but LinkNode is a plain anchor helper (no react-router),
// so no router provider is needed.
describe('YourIgnoreList (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<YourIgnoreList data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<YourIgnoreList data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// The page gets the shared user object, which says `admin`/`chanop`, not `is_admin`/`is_chanop` (#4874)
describe('YourIgnoreList check on another user', () => {
  const user = (flags) => ({ node_id: 2, title: 'someone', ...flags })
  it('is offered to admins', () => {
    render(<YourIgnoreList data={fixture.contentData} e2={fixture} user={user({ admin: true })} />)
    expect(screen.getByText(/Check on user:/)).toBeInTheDocument()
  })
  it('is offered to chanops', () => {
    render(<YourIgnoreList data={fixture.contentData} e2={fixture} user={user({ chanop: true })} />)
    expect(screen.getByText(/Check on user:/)).toBeInTheDocument()
  })
  it('is not offered to members', () => {
    render(<YourIgnoreList data={fixture.contentData} e2={fixture} user={user({})} />)
    expect(screen.queryByText(/Check on user:/)).toBeNull()
  })
})

// The page sends a code, the words live here (#4781)
describe('YourIgnoreList lookup messages', () => {
  it.each([
    ['no_username', 'No other given'],
    ['no_such_user', 'User not found'],
  ])('%s', (error, text) => {
    const { container } = render(<YourIgnoreList data={{ error }} user={{ admin: true }} />)
    expect(container.querySelector('.ignore-list__error').textContent).toBe(text)
  })
})
