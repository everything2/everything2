import React from 'react'
import { render, screen } from '@testing-library/react'
import SiteTrajectory from './SiteTrajectory'
import fixture from '../../__fixtures__/pagestate/site_trajectory.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
const pageData = { type: 'site_trajectory', back_to_year: 2021, current_year: 2026 }
const member = { title: 'normaluser1', guest: false }

const answerWith = (body) => {
  global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve(body) }))
}

describe('SiteTrajectory', () => {
  const realFetch = global.fetch
  afterEach(() => { global.fetch = realFetch })

  it('asks guests to sign in, without requesting the data', () => {
    answerWith({ success: 0, error: 'You must be logged in to view site trajectory data.' })
    const { container } = render(<SiteTrajectory data={pageData} user={{ title: 'Guest User', guest: true }} />)
    expect(container).toHaveTextContent('Sign in to view Site Trajectory')
    expect(screen.getByRole('link', { name: 'Sign in' })).toHaveAttribute('href', '/title/Login')
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('shows members the report', async () => {
    answerWith({
      success: 1,
      data: [{ year: 2026, month: 3, writeup_count: 12, user_count: 7, cool_count: 6, cnw_ratio: '0.50' }]
    })
    render(<SiteTrajectory data={pageData} user={member} />)
    expect(await screen.findByText('3/2026')).toBeInTheDocument()
    expect(screen.getByText('0.50')).toBeInTheDocument()
    expect(screen.queryByText(/Sign in/)).toBeNull()
  })

  it('shows the error the server gives, such as after being signed out elsewhere', async () => {
    answerWith({ success: 0, error: 'You must be logged in to view site trajectory data.' })
    render(<SiteTrajectory data={pageData} user={member} />)
    expect(await screen.findByText(/You must be logged in to view site trajectory data/)).toBeInTheDocument()
  })
})

describe('SiteTrajectory (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<SiteTrajectory data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<SiteTrajectory data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})
