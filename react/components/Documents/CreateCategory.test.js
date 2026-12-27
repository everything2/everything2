import React from 'react'
import { fireEvent, waitFor, showPage } from '../../test-utils'
import CreateCategory from './CreateCategory'

// Mock Tiptap editor - the real editor requires a DOM environment.
jest.mock('@tiptap/react', () => ({
  useEditor: jest.fn(() => ({
    commands: { setContent: jest.fn() },
    getHTML: jest.fn(() => '<p>Category description</p>'),
  })),
  EditorContent: () => <div data-testid="editor-content">Mock Editor Content</div>,
}))

jest.mock('../Editor/MenuBar', () => () => <div data-testid="menu-bar">Mock Menu Bar</div>)
jest.mock('../Editor/PreviewContent', () => () => <div data-testid="preview">Mock Preview</div>)
jest.mock('../Editor/EditorModeToggle', () => () => <div data-testid="mode-toggle">Mock Toggle</div>)
jest.mock('../Editor/E2LinkExtension', () => ({
  E2Link: {},
  convertToE2Syntax: jest.fn((html) => html),
}))
jest.mock('../Editor/RawBracketExtension', () => ({
  RawBracket: {},
  convertRawBracketsToEntities: jest.fn((html) => html),
  convertEntitiesToRawBrackets: jest.fn((html) => html),
}))
jest.mock('../Editor/E2HtmlSanitizer', () => ({
  normalizeEditorHtml: jest.fn((html) => html),
}))
jest.mock('../Editor/useE2Editor', () => ({
  getE2EditorExtensions: jest.fn(() => []),
}))

const FORM = { success: 1, usergroups: [{ node_id: 40, title: 'edev' }], guest_user_id: 1 }
const MEMBER = { node_id: 123, title: 'alice', level: 5 }
const show = (answer = FORM, post, user = MEMBER) => showPage(<CreateCategory user={user} />, '/api/category/form', answer, post)
const answering = (answer) => jest.fn(async () => ({ ok: true, json: async () => answer }))
const nameIt = (container, name) => {
  const input = container.querySelector('.create-category__text-input')
  if (name) fireEvent.change(input, { target: { value: name } })
  fireEvent.submit(input.closest('form'))
}
const problem = (container) => container.querySelector('.create-category__error-box[role="alert"]')

afterEach(() => { delete global.fetch })

describe('creating a category', () => {
  let originalLocation
  beforeEach(() => {
    originalLocation = window.location
    delete window.location
    window.location = { href: '' }
  })
  afterEach(() => { window.location = originalLocation })

  it('makes it theirs unless they choose otherwise, and goes there', async () => {
    const post = answering({ success: 1, node_id: 999 })
    const { container } = await show(FORM, post)
    nameIt(container, 'My Category')
    await waitFor(() => expect(window.location.href).toBe('/node/999'))
    expect(post.mock.calls.map(([url, { body }]) => [url, JSON.parse(body)])).toEqual([
      ['/api/category/create', { title: 'My Category', maintainer: 123, doctext: '<p>Category description</p>' }],
    ])
  })

  it('offers themselves, anyone, and each of their usergroups as maintainer', async () => {
    const { container } = await show()
    expect([...container.querySelectorAll('option')].map((o) => [o.value, o.textContent]))
      .toEqual([['123', 'Me (alice)'], ['1', 'Any Noder'], ['40', 'edev (usergroup)']])
  })

  it("shows the server's reason when it refuses (#4663)", async () => {
    const { container } = await show(FORM, answering({ success: 0, error: 'You must belong to that usergroup to make it the maintainer' }))
    nameIt(container, 'My Category')
    await waitFor(() => expect(problem(container)).toHaveTextContent('You must belong to that usergroup to make it the maintainer'))
    expect(window.location.href).toBe('')
    expect(container.querySelector('.create-category__submit-button')).not.toBeDisabled()
  })

  it('asks for a name before asking the server', async () => {
    const post = answering({})
    const { container } = await show(FORM, post)
    nameIt(container)
    expect(problem(container)).toHaveTextContent('Please enter a category name.')
    expect(post).not.toHaveBeenCalled()
  })
})

it('links by name to real pages (#4870)', async () => {
  const { container } = await show()
  const all = [...container.querySelectorAll('a')].map((a) => [a.textContent, a.getAttribute('href')])
  expect(all.filter(([text]) => text.startsWith('/'))).toEqual([])
  expect(all).toEqual(expect.arrayContaining([
    ['Everything2 Help', '/title/Everything2 Help'],
    ['Everything2 Categories', '/title/Display Categories'],
    ['category', '/title/category'],
    ['usergroup', '/title/Everything2 Usergroups'],
    ['category display page', '/title/Display Categories'],
  ]))
})

describe('for someone who cannot create one', () => {
  it('explains the level rule under the introduction (#4872)', async () => {
    const { container } = await show({ success: 1, state: 'needs_level' })
    expect(container.querySelector('form')).toBeNull()
    expect(container.querySelector('.create-category__warning-box').textContent)
      .toBe('You can create and add to categories once you reach Level 2.')
    expect(container.textContent).toContain("alice's Favorite Movies")
  })

  it('tells someone forbidden from it', async () => {
    const { container } = await show({ success: 1, state: 'forbidden' })
    expect(container.textContent).toBe('You are forbidden from creating categories.')
  })
})
