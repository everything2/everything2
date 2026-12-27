import React from 'react'
import { showPage } from '../../test-utils'
import EverythingFinger from './EverythingFinger'

const show = (users) => showPage(<EverythingFinger />, '/api/everything_finger', { success: 1, users })

// "There are currently 1 user" (#4875)
describe('EverythingFinger count wording', () => {
  const online = (total) => Array.from({ length: total }, (_, n) => ({ user_id: n + 2, username: `noder ${n}`, flags: [], room: null }))
  it.each([
    [1, 'There is currently 1 user on Everything2'],
    [2, 'There are currently 2 users on Everything2'],
  ])('%s online', async (total, text) => {
    const { container } = await show(online(total))
    expect(container.querySelector('.e2-finger__intro').textContent).toBe(text)
  })
})

// The page sends what each flag is, how it looks is decided here (#4781)
describe('EverythingFinger flags', () => {
  const cell = async (flag) => {
    const { container } = await show([{ user_id: 2, username: 'someone', flags: [flag], room: null }])
    return container.querySelector('.e2-finger__flags span span')
  }
  it.each([
    ['invisible', 'invis', ''],
    ['admin', '@', 'Administrator'],
    ['editor', '$', 'Content Editor'],
    ['developer', '%', 'Developer'],
  ])('%s', async (type, text, title) => {
    const flag = await cell({ type })
    expect(flag.textContent.trim()).toBe(text)
    expect(flag.title).toBe(title)
  })
  it.each([
    [3, 'e2-finger__newbie--highlight'],
    [4, 'e2-finger__newbie'],
  ])('newbie, day %s', async (days, className) => {
    const flag = await cell({ type: 'newbie', days })
    expect(flag).toHaveTextContent(String(days))
    expect(flag.className).toBe(className)
    expect(flag.title).toBe(`Account is ${days} days old`)
  })
})

it('says when nobody is here', async () => {
  expect((await show([])).container.textContent).toBe('No users are logged in!')
})
