import React from 'react'
import { render, screen } from '../../test-utils'
import Everything2Elsewhere from './Everything2Elsewhere'

it('lists where else to find us, and tells members who to complain to', () => {
  render(<Everything2Elsewhere user={{ title: 'alice' }} />)
  expect(screen.getAllByRole('listitem')).toHaveLength(6)
  expect(screen.getByRole('link', { name: 'Oolong' })).toHaveAttribute('href', '/user/Oolong')
})

it('leaves the complaints line out for guests', () => {
  render(<Everything2Elsewhere user={{ guest: true }} />)
  expect(screen.queryByText(/Complaints/)).toBeNull()
})
