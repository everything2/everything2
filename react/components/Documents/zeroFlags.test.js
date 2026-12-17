import React from 'react'
import { render } from '@testing-library/react'
import E2Poll from './E2Poll'
import E2client from './E2client'
import Debatecomment from './Debatecomment'
import CollaborationEdit from './CollaborationEdit'
import UserEdit from './UserEdit'
import EverythingsMostWanted from './EverythingsMostWanted'
import poll from '../../__fixtures__/pagestate/e2poll.json'
import client from '../../__fixtures__/pagestate/e2client.json'
import comment from '../../__fixtures__/pagestate/debatecomment.json'
import collaboration from '../../__fixtures__/pagestate/collaborationEdit.json'
import userEdit from '../../__fixtures__/pagestate/user_edit.json'
import wanted from '../../__fixtures__/pagestate/everything_s_most_wanted.json'

// The server sends yes/no flags as 1/0, and React prints a 0 left by `{flag && <x/>}` (#4846).
// A page must read the same whether a flag is off as 0 or as false.
const pages = {
  'a poll': [E2Poll, (off) => ({
    ...poll.contentData,
    poll: { ...poll.contentData.poll, can_edit: off },
    user: { ...poll.contentData.user, is_admin: off },
  })],
  'a client': [E2client, (off) => ({ ...client.contentData, can_edit: off })],
  'a debate comment with a reply': [Debatecomment, (off) => ({
    ...comment.contentData,
    can_edit: off,
    can_reply: off,
    children: [{ node_id: 1, title: 'a reply', doctext: 'Agreed.' }],
  })],
  'collaboration edit': [CollaborationEdit, (off) => ({ ...collaboration.contentData, can_manage_members: off })],
  'profile edit, with a picture': [UserEdit, (off) => ({
    ...userEdit.contentData,
    can_have_image: off,
    user: { ...userEdit.contentData.user, imgsrc: 'someone.png' },
  })],
  "Everything's Most Wanted": [EverythingsMostWanted, (off) => ({
    ...wanted.contentData, can_post: off, is_sheriff: off, is_admin: off,
  })],
}

describe('flags sent as 0', () => {
  it.each(Object.entries(pages))('%s shows no stray 0', (_name, [Page, data]) => {
    const text = (off) => {
      const { container, unmount } = render(<Page data={data(off)} user={{ admin: false, editor: false }} />)
      const shown = container.textContent
      unmount()
      return shown
    }
    const expected = text(false)
    expect(expected).not.toBe('')
    expect(text(0)).toBe(expected)
  })
})
