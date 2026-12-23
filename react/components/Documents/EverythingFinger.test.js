import React from 'react'
import { render } from '@testing-library/react'
import EverythingFinger from './EverythingFinger'
import fixture from '../../__fixtures__/pagestate/everything_finger.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EverythingFinger (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EverythingFinger data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EverythingFinger data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// "There are currently 1 user" (#4875)
describe('EverythingFinger count wording', () => {
  const page = (total) => ({ type: 'everything_finger', total, users: [] })
  it.each([
    [1, 'There is currently 1 user on Everything2'],
    [2, 'There are currently 2 users on Everything2'],
  ])('%s online', (total, text) => {
    const { container } = render(<EverythingFinger data={page(total)} />)
    expect(container.querySelector('.e2-finger__intro').textContent).toBe(text)
  })
})

// The page sends what each flag is, how it looks is decided here (#4781)
describe('EverythingFinger flags', () => {
  const cell = (flag) => {
    const { container } = render(<EverythingFinger data={{ total: 1, users: [{ user_id: 2, username: 'someone', flags: [flag], room: null }] }} />)
    return container.querySelector('.e2-finger__flags span span')
  }
  it.each([
    ['invisible', 'invis', ''],
    ['admin', '@', 'Administrator'],
    ['editor', '$', 'Content Editor'],
    ['developer', '%', 'Developer'],
  ])('%s', (type, text, title) => {
    expect(cell({ type }).textContent.trim()).toBe(text)
    expect(cell({ type }).title).toBe(title)
  })
  it.each([
    [3, 'e2-finger__newbie--highlight'],
    [4, 'e2-finger__newbie'],
  ])('newbie, day %s', (days, className) => {
    const flag = cell({ type: 'newbie', days })
    expect(flag).toHaveTextContent(String(days))
    expect(flag.className).toBe(className)
    expect(flag.title).toBe(`Account is ${days} days old`)
  })
})
