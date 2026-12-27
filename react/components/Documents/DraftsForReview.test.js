import React from 'react'
import { render, screen, waitForElementToBeRemoved } from '@testing-library/react'
import { mockApi } from '../../test-utils'
import DraftsForReview from './DraftsForReview'

afterEach(() => { delete global.fetch })

const draft = { title: 'A pending draft', author: 'normaluser1', author_id: 12345, publishtime: '2026-06-01 12:00:00' }
const show = async (user, answer) => {
  mockApi({ '/api/drafts_for_review': answer })
  const view = render(<DraftsForReview user={user} />)
  await waitForElementToBeRemoved(() => screen.queryByText('Loading...'))
  return view
}

describe('DraftsForReview', () => {
  it('shows an editor the notes', async () => {
    const { container } = await show({ editor: true }, { success: 1, drafts: [
      { ...draft, notecount: 3, latestnote: '2026-06-02: needs work' }, { ...draft, title: 'Another', notecount: 0, latestnote: '' }
    ] })
    expect(container.textContent).toContain('Notes')
    expect(screen.getByText('3')).toHaveAttribute('title', '3 notes; latest: 2026-06-02: needs work')
    expect(screen.getByText('Another').closest('tr').cells[2].textContent.trim()).toBe('')
  })

  it.each([[{ editor: false }], [undefined]])('shows %j the drafts without them (#4390)', async (user) => {
    const { container } = await show(user, { success: 1, drafts: [draft] })
    expect(screen.getByText('A pending draft')).toBeInTheDocument()
    expect(screen.getByText('normaluser1')).toHaveAttribute('href', '/?node_id=12345')
    expect(container.textContent).not.toContain('Notes')
  })

  it('says when none are waiting', async () => {
    const { container } = await show({}, { success: 1, drafts: [] })
    expect(container.textContent).toBe('No drafts are currently awaiting review.')
  })

  it('shows an error', async () => {
    const { container } = await show({}, { success: 0, error: 'Review publication status not found' })
    expect(container.querySelector('.drafts-for-review__error').textContent).toBe('Review publication status not found')
  })
})
