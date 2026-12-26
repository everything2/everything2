import { StrictMode } from 'react'
import { renderHook } from '@testing-library/react'
import { useDocumentMeta } from './useDocumentMeta'
import pages from '../../tests/fixtures/page-meta.json'

// The head as { tag: value }. Two of the same tag would show up as a list, a missing one not at all.
const headTags = () => {
  const tags = {}
  document.head.querySelectorAll('title, link, meta, script').forEach((tag) => {
    const name = tag.getAttribute('property') || tag.getAttribute('name') || tag.getAttribute('rel') || tag.tagName
    const value = tag.getAttribute('content') || tag.getAttribute('href') ||
      (tag.tagName === 'SCRIPT' ? JSON.parse(tag.textContent) : tag.textContent)
    tags[name] = name in tags ? [].concat(tags[name], value) : value
  })
  return tags
}

const serverHead = (name) => {
  document.head.innerHTML = pages[name].head
  return headTags()
}

const names = Object.keys(pages)
const moves = names.flatMap((from) => names.filter((to) => to !== from).map((to) => [from, to]))

afterEach(() => { document.head.innerHTML = '' })

// t/441_client_router_meta.t checks that the server still sends what the fixture holds
it.each(moves)('from %s to %s: the head becomes the one the server sends', (from, to) => {
  const wanted = serverHead(to)
  const before = serverHead(from)
  const { unmount } = renderHook(() => useDocumentMeta(pages[to].meta))
  expect(headTags()).toEqual(wanted)
  unmount()
  expect(headTags()).toEqual(before)
})

it('follows several pages, and keeps the tags the server sent', () => {
  const wanted = Object.fromEntries(names.map((name) => [name, serverHead(name)]))
  const first = serverHead('e2node')
  const canonical = document.head.querySelector('link[rel=canonical]')
  const { rerender, unmount } = renderHook(({ meta }) => useDocumentMeta(meta), { initialProps: { meta: undefined } })
  expect(headTags()).toEqual(first)

  for (const name of ['writeup', 'home', 'user', 'writeup']) {
    rerender({ meta: pages[name].meta })
    expect(headTags()).toEqual(wanted[name])
  }
  expect(document.head.querySelector('link[rel=canonical]')).toBe(canonical)

  rerender({ meta: undefined })
  expect(headTags()).toEqual(first)
  unmount()
  expect(headTags()).toEqual(first)
})

it('makes the tags when there are none, and takes them away again', () => {
  const wanted = serverHead('writeup')
  document.head.innerHTML = ''
  const { unmount } = renderHook(() => useDocumentMeta(pages.writeup.meta), { wrapper: StrictMode })
  expect(headTags()).toEqual(wanted)
  unmount()
  expect(headTags()).toEqual({ TITLE: '' })
})

it('leaves the rest of the head alone', () => {
  serverHead('home')
  document.head.insertAdjacentHTML('beforeend', '<meta name="viewport" content="width=device-width"><link rel="icon" href="/x.ico">')
  renderHook(() => useDocumentMeta(pages.user.meta))
  expect(headTags()).toMatchObject({ viewport: 'width=device-width', icon: '/x.ico' })
})
