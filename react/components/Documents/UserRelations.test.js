import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import UserRelations from './UserRelations'

const show = (answer) => {
  mockApi({ '/api/user_relations': answer })
  return render(<UserRelations />)
}
const answer = {
  success: 1, e2contact_node_id: 11, chanops_node_id: 12, leader: { node_id: 21, title: 'mauler' }, director: null,
  e2contact_members: [{ node_id: 31, title: 'Alice' }], chanops_members: [{ node_id: 32, title: 'Bob' }, { node_id: 33, title: 'Carol' }],
}
const listAfter = (text) => [...screen.getByText(text).nextElementSibling.querySelectorAll('a')].map((link) => [link.textContent, link.getAttribute('href')])

afterEach(() => { delete global.fetch })

describe('UserRelations', () => {
  it('lists the members of both groups', async () => {
    show(answer)
    expect(screen.getByText('Loading...')).toBeInTheDocument()
    expect(await screen.findByRole('link', { name: 'e2contact' })).toHaveAttribute('href', '/node/11')
    expect(screen.getByRole('link', { name: 'mauler' })).toHaveAttribute('href', '/node/21')
    expect(screen.queryByRole('link', { name: 'Tem42' })).toBeNull()
    expect(listAfter('They are supported by:')).toEqual([['Alice', '/node/31']])
    expect(listAfter('The present members of chanops are:')).toEqual([['Bob', '/node/32'], ['Carol', '/node/33']])
  })

  it('falls back to the names it was written with when a group is empty', async () => {
    show({ ...answer, chanops_members: [] })
    await screen.findByRole('link', { name: 'chanops' })
    expect(listAfter('The present members of chanops are:').map(([name]) => name)).toContain('riverrun')
  })

  it("shows only the API's reason when it refuses", async () => {
    const { container } = show({ success: 0, error: 'Editors only' })
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
    expect(container.textContent).toBe('Editors only')
  })
})
