import React from 'react'
import { render, act } from '@testing-library/react'
import E2Poll from './E2Poll'
import E2client from './E2client'
import Debatecomment from './Debatecomment'
import CollaborationEdit from './CollaborationEdit'
import UserEdit from './UserEdit'
import poll from '../../__fixtures__/pagestate/e2poll.json'
import client from '../../__fixtures__/pagestate/e2client.json'
import comment from '../../__fixtures__/pagestate/debatecomment.json'
import collaboration from '../../__fixtures__/pagestate/collaborationEdit.json'
import userEdit from '../../__fixtures__/pagestate/user_edit.json'

// The server sends yes/no flags as 1/0, and React prints a 0 left by `{flag && <x/>}` (#4846).
// A page must read the same whether a flag is off as 0 or as false.
const pages = {
  'a poll': [E2Poll, (off) => ({
    ...poll.contentData,
    poll: { ...poll.contentData.poll, can_edit: off },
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
}

describe('flags sent as 0', () => {
  beforeEach(() => {
    global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: async () => ({ success: 1, doctext: 'Our text', public: 0 }) }))
  })
  afterEach(() => { delete global.fetch })

  it.each(Object.entries(pages))('%s shows no stray 0', async (_name, [Page, data]) => {
    const text = async (off) => {
      const { container, unmount } = render(<Page data={data(off)} user={{ admin: false, editor: false }} />)
      await act(async () => {})
      const shown = container.textContent
      unmount()
      return shown
    }
    const expected = await text(false)
    expect(expected).not.toBe('')
    expect(await text(0)).toBe(expected)
  })
})
