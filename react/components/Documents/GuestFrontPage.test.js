import React from 'react'
import { render } from '@testing-library/react'
import GuestFrontPage from './GuestFrontPage'
import fixture from '../../__fixtures__/pagestate/guest_front_page.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('GuestFrontPage (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<GuestFrontPage data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<GuestFrontPage data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('GuestFrontPage welcome', () => {
  it('needs nothing from the server (#4781)', () => {
    const { container } = render(<GuestFrontPage data={{ type: 'guest_front_page' }} e2={{}} />)
    expect(container.querySelector('.guest-hero-headline').textContent).toBe('Everything2')
    expect(container.querySelector('.guest-hero-tagline').textContent).toBe('A community-driven writing platform since 1999')
    expect(container.querySelector('.guest-hero-description').textContent).toBe('Our writers explore everything from personal narratives to technical deep-dives, fiction to philosophy, book reviews to recipes, travel journals to dream logs - all in a space that values craft, curiosity, and genuine human expression.')
    const button = container.querySelector('.guest-cta-button')
    expect(button.textContent).toBe('Start Reading')
    expect(button.getAttribute('href')).toBe('/title/Cool%20Archive')
  })
})
