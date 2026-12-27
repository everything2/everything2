import React from 'react'
import { screen } from '@testing-library/react'
import ChatterboxHelpTopics from './ChatterboxHelpTopics'
import { showPage } from '../../test-utils'

afterEach(() => { delete global.fetch })

it('lists the topics by name, leaving out other names for the same thing', async () => {
  await showPage(<ChatterboxHelpTopics />, '/api/chatterbox_help_topics', {
    success: 1, helpuser: { node_id: 1080927, title: 'Virgil' }, helptopics: { writeup: 'What you write', article: '/help writeup ', chat: 'Talk' },
  })
  expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual(['/help chat', '/help writeup'])
  expect(screen.getByRole('link', { name: 'Virgil' })).toBeInTheDocument()
})

it('says when there are none to list', async () => {
  await showPage(<ChatterboxHelpTopics />, '/api/chatterbox_help_topics', { success: 0, error: 'The help topics are missing.' })
  expect(screen.getByText('The help topics are missing.')).toHaveClass('error-message')
})
