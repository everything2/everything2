import React from 'react'
import { render, screen, act } from '@testing-library/react'
import MyAchievements from './MyAchievements'
import { mockPage } from '../../test-utils'

const strong = (id, name) => ({ id, display: `<strong>${name}</strong>`, type: 'writeup', subtype: null })
const now = {
  success: 1,
  achieved: [strong(1, 'Old Friend')],
  unachieved: [strong(2, 'Iron Noder'), strong(3, 'Cooled')],
  achieved_count: 1,
  total_count: 3,
}
const json = (body) => Promise.resolve({ ok: true, json: async () => body })
const lists = () => screen.getAllByRole('list').map((ul) => [...ul.children].map((li) => li.textContent))
const total = () => screen.getByText(/You have reached/).textContent

// The list, and the check for new ones the page makes by itself
const show = async (check = () => json({ ...now, awarded: [] }), list = now) => {
  const post = jest.fn(check)
  mockPage('/api/achievements', list, post)
  render(<MyAchievements />)
  await act(async () => {})
  return post
}

describe('MyAchievements', () => {
  afterEach(() => { delete global.fetch })

  it('shows the list, and checks once for new ones', async () => {
    const post = await show()
    expect(lists()).toEqual([['Old Friend'], ['Iron Noder', 'Cooled']])
    expect(total()).toMatch(/1 out of a total of 3/)
    expect(screen.queryByText(/You just earned/)).toBeNull()
    expect(post.mock.calls).toEqual([['/api/achievements/check', expect.objectContaining({ method: 'POST', credentials: 'same-origin' })]])
    expect(post.mock.calls[0][1].body).toBeUndefined()
  })

  it.each([
    [[2], 'You just earned a new achievement!'],
    [[2, 3], 'You just earned 2 new achievements!'],
  ])('announces %j and moves them to the earned list', async (awarded, text) => {
    const isNew = ({ id }) => awarded.includes(id)
    await show(() => json({
      ...now, awarded, achieved: [...now.achieved, ...now.unachieved.filter(isNew)],
      unachieved: now.unachieved.filter((a) => !isNew(a)), achieved_count: 1 + awarded.length,
    }))
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(lists()[0]).toHaveLength(1 + awarded.length)
    expect(total()).toMatch(new RegExp(`${1 + awarded.length} out of a total of 3`))
  })

  it('shows the checked list even when it arrives first', async () => {
    let answerList
    const checked = { ...now, awarded: [2, 3], achieved: [...now.achieved, ...now.unachieved], unachieved: [], achieved_count: 3 }
    global.fetch = jest.fn((url, options) => options.method === 'POST' ? json(checked) : new Promise((resolve) => { answerList = () => resolve({ json: async () => now }) }))
    render(<MyAchievements />)
    await act(async () => {})
    expect(lists()).toEqual([['Old Friend', 'Iron Noder', 'Cooled']])
    await act(async () => answerList())
    expect(lists()).toEqual([['Old Friend', 'Iron Noder', 'Cooled']])
    expect(screen.getByText("You've earned all available achievements!")).toBeInTheDocument()
  })

  // The check runs by itself, so a failure stays quiet and the list stays as it was
  it.each([
    ['the server refuses', () => json({ success: 0, error: 'You must be signed in to check your achievements' })],
    ['the server breaks', () => Promise.resolve({ ok: false, status: 500, json: async () => { throw new Error('not json') } })],
    ['the network fails', () => Promise.reject(new Error('offline'))],
  ])('keeps the list when %s', async (_, answer) => {
    await show(answer)
    expect(lists()).toEqual([['Old Friend'], ['Iron Noder', 'Cooled']])
    expect(screen.queryByText(/You just earned/)).toBeNull()
  })

  it("says why there's no list", async () => {
    await show(() => json({ success: 0 }), { success: 0, error: 'Login required' })
    expect(screen.getByText('Login required')).toHaveClass('error-message')
  })

  it('turns bracket links in a display into links', async () => {
    const listed = { ...now, achieved: [{ id: 7, display: '<strong>[THE IRON NODER CHALLENGE|IRON NODER]</strong><br /><i>30 writeups</i>' }] }
    await show(() => json({ success: 0 }), listed)
    expect(screen.getByText('IRON NODER').closest('a')).toBeTruthy()
    expect(screen.queryByText(/\[THE IRON NODER/)).toBeNull()
  })
})
