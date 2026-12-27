import React from 'react'
import { screen } from '@testing-library/react'
import YourGravatar from './YourGravatar'
import { showPage } from '../../test-utils'

const STYLES = ['default', 'identicon', 'monsterid', 'wavatar']
const address = (size, style) => `http://www.gravatar.com/avatar/abc123?${style === 'default' ? '' : `d=${style}&`}s=${size}`
const gravatars = [16, 32].map((size) => ({ size, urls: STYLES.map((style) => ({ style, url: address(size, style) })) }))

afterEach(() => { delete global.fetch })

it('shows each size in each style', async () => {
  const { container } = await showPage(<YourGravatar />, '/api/your_gravatar', { success: 1, gravatars })
  const sections = [...container.querySelectorAll('.your-gravatar__size-section')]
  expect(sections.map((s) => s.querySelector('.your-gravatar__size-label').textContent)).toEqual(['16 pixels', '32 pixels'])
  sections.forEach((section, i) => {
    expect([...section.querySelectorAll('img')].map((img) => img.getAttribute('src'))).toEqual(gravatars[i].urls.map(({ url }) => url))
    expect([...section.querySelectorAll('.your-gravatar__style-label')].map((l) => l.textContent)).toEqual(STYLES)
  })
  expect(screen.queryByText('Your Gravatar')).toBeNull() // the page header has the title (#4743)
})

it('shows why not', async () => {
  await showPage(<YourGravatar />, '/api/your_gravatar', { success: 0, error: 'Login required' })
  expect(screen.getByText('Login required')).toHaveClass('error-message')
})
