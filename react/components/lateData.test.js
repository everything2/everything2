import React from 'react'
import { render, act } from '@testing-library/react'
import BlindVotingBooth from './Documents/BlindVotingBooth'
import Document from './Documents/Document'
import UserEdit from './Documents/UserEdit'
import Usergroup from './Documents/Usergroup'
import document from '../__fixtures__/pagestate/document.json'
import userEdit from '../__fixtures__/pagestate/user_edit.json'
import usergroup from '../__fixtures__/pagestate/usergroup.json'

// These components show something else, or nothing, until they have their data. Getting it (or
// losing it) while mounted has to work: with hooks both above and below the early return, React
// throws (#4611).
const writeup = { node_id: 5, title: 'tea (thing)', author: { node_id: 6, title: 'alice' }, doctext: 'Leaves.' }
const page = (fixture) => [{ data: {}, user: fixture.user }, { data: fixture.contentData, user: fixture.user }]

const cases = [
  ['BlindVotingBooth', BlindVotingBooth, { data: { state: 'no_votes_left' } }, { data: { writeup, votesLeft: 5 } }],
  ['Document', Document, ...page(document)],
  ['UserEdit', UserEdit, ...page(userEdit)],
  ['Usergroup', Usergroup, ...page(usergroup)],
]

describe('page data that arrives or goes away while mounted', () => {
  beforeEach(() => {
    global.fetch = jest.fn(async () => ({ ok: true, json: async () => ({ success: 0 }) }))
  })
  afterEach(() => { delete global.fetch })

  const show = async (Component, first, then) => {
    let view
    await act(async () => { view = render(<Component {...first} />) })
    const before = view.container.innerHTML
    await act(async () => { view.rerender(<Component {...then} />) })
    expect(view.container.innerHTML).not.toBe(before)
  }

  it.each(cases)('%s: arrives', (_name, Component, without, withData) => show(Component, without, withData))
  it.each(cases)('%s: goes away', (_name, Component, without, withData) => show(Component, withData, without))
})
