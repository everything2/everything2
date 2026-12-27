import React from 'react'
import { screen } from '@testing-library/react'
import EdevFAQ from './EdevFAQ'
import { showPage } from '../../test-utils'

afterEach(() => { delete global.fetch })

it.each([
  [1, /You, N-Wing, are a respected \(haha, yeah, right!\) member of the edev group/],
  [0, /You, N-Wing, are not a member of the edev group/],
])('tells the reader whether they are in edev: %s', async (is_edev, text) => {
  const { container } = await showPage(<EdevFAQ user={{ title: 'N-Wing' }} />, '/api/edev_faq', { success: 1, is_edev })
  expect(container.textContent).toMatch(text)
})

it('shows why not', async () => {
  await showPage(<EdevFAQ />, '/api/edev_faq', { success: 0, error: 'Not today' })
  expect(screen.getByText('Not today')).toHaveClass('error-message')
})
