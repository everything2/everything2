import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import YourNodeshells from './YourNodeshells'

afterEach(() => { delete global.fetch; openAt() })

const me = { node_id: 2, title: 'someone' }
const shells = (over = {}) => ({ success: 1, for_user: me, state: null, nodeshells: [{ node_id: 40, title: 'an empty node' }], ...over })

describe('YourNodeshells', () => {
  it('lists your own', async () => {
    const fetch = mockApi({ '/api/nodeshells': shells() })
    const { container } = render(<YourNodeshells user={me} />)
    expect(await screen.findByText('an empty node')).toBeInTheDocument()
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/nodeshells'])
    expect(container.querySelector('p').textContent).toBe('Your nodeshells:')
  })

  it("lists those of the member in the address", async () => {
    openAt('?username=root')
    const fetch = mockApi({ '/api/nodeshells': shells({ for_user: { node_id: 113, title: 'root' }, nodeshells: [] }) })
    const { container } = render(<YourNodeshells user={me} />)
    expect(await screen.findByText('No nodeshells found')).toBeInTheDocument()
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/nodeshells?username=root'])
    expect(container.querySelector('p').textContent).toBe("root's nodeshells:")
  })

  it('says when the name is nobody, above your own', async () => {
    openAt('?username=nobody')
    mockApi({ '/api/nodeshells': shells({ state: 'no_such_user' }) })
    const { container } = render(<YourNodeshells user={me} />)
    expect(await screen.findByText('an empty node')).toBeInTheDocument()
    expect(container.querySelector('.your-nodeshells__error').textContent).toBe('User not found')
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/nodeshells': { success: 0, error: 'Login required' } })
    render(<YourNodeshells user={me} />)
    expect(await screen.findByText('Login required')).toBeInTheDocument()
  })
})
