import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import SiteTrajectory from './SiteTrajectory'

afterEach(() => { delete global.fetch; openAt() })

const report = (over = {}) => ({
  success: 1, current_year: 2026, back_to_year: 2021,
  data: [{ year: 2026, month: 3, writeup_count: 12, user_count: 7, cool_count: 6, cnw_ratio: '0.50' }],
  ...over
})
const show = async (search, answer = report()) => {
  openAt(search)
  const fetch = mockApi({ '/api/trajectory/get_data': answer })
  render(<SiteTrajectory />)
  await screen.findByText('3/2026')
  return () => fetch.mock.calls.map(([url]) => url)
}

describe('SiteTrajectory', () => {
  it('shows the report, from the year the API picks', async () => {
    const asked = await show('')
    expect(asked()).toEqual(['/api/trajectory/get_data'])
    expect(screen.getByText('0.50')).toBeInTheDocument()
    const years = screen.getByRole('combobox')
    expect(years).toHaveValue('2021')
    expect(years.options).toHaveLength(28)
    expect(years.options[0].textContent).toBe('2026')
    expect(years.options[27].textContent).toBe('1999 (not suggested)')
  })

  it.each([
    ['?y=2015', '2015'],
    ['?y=3', '1999'],
  ])('goes back to the year in %s', async (search, year) => {
    const asked = await show(search, report({ back_to_year: Number(year) }))
    expect(asked()).toEqual([`/api/trajectory/get_data?back_to_year=${year}`])
    expect(screen.getByRole('combobox')).toHaveValue(year)
  })

  it('asks again when another year is chosen', async () => {
    const asked = await show('', (url) => report({ back_to_year: url.includes('=2005') ? 2005 : 2021 }))
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '2005' } })
    expect(await screen.findByRole('combobox')).toHaveValue('2005')
    expect(asked()[1]).toBe('/api/trajectory/get_data?back_to_year=2005')
  })

  it('shows the error the server gives, such as after being signed out elsewhere', async () => {
    mockApi({ '/api/trajectory/get_data': { success: 0, error: 'You must be logged in to view site trajectory data.' } })
    render(<SiteTrajectory />)
    expect(await screen.findByText(/You must be logged in to view site trajectory data/)).toBeInTheDocument()
  })
})
