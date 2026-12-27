import fs from 'fs'
import path from 'path'
import { WRITEUPTYPES, parseDraftTitle, isLogTitle, suggestWriteuptype } from './publishDefaults'

it('knows every writeup type', () => {
  const files = fs.readdirSync(path.join(__dirname, '../../nodepack/writeuptype'))
  expect(WRITEUPTYPES).toEqual(files.map((file) => file.replace('.xml', '')).sort())
})

describe('parseDraftTitle', () => {
  it.each([
    ['good poetry (thing)', { e2nodeTitle: 'good poetry', writeuptypeName: 'thing' }],
    ['good poetry (Idea)', { e2nodeTitle: 'good poetry', writeuptypeName: 'Idea' }],
    ['good poetry (1)', { e2nodeTitle: 'good poetry', writeuptypeName: '1' }],
    ['Mercury (planet)', { e2nodeTitle: 'Mercury (planet)' }],
    ['Orwell (1984)', { e2nodeTitle: 'Orwell (1984)' }],
    ['good poetry', { e2nodeTitle: 'good poetry' }],
    ['', { e2nodeTitle: '' }],
    [undefined, { e2nodeTitle: '' }],
  ])('%s', (title, expected) => {
    expect(parseDraftTitle(title)).toEqual(expected)
  })
})

describe('isLogTitle', () => {
  it.each(['December 22, 2026', 'may 1, 2001', 'Dream Log: December 22, 2026', 'editor log: May 2003', 'root log: new servers'])(
    '%s is a log', (title) => expect(isLogTitle(title)).toBe(true)
  )

  it.each(['December', 'December 22', 'The night of December 22, 2026', 'Dream logs', 'Captain Log: 1', '', undefined])(
    '%s is not', (title) => expect(isLogTitle(title)).toBe(false)
  )
})

describe('suggestWriteuptype', () => {
  const types = [{ node_id: 1, title: 'thing' }, { node_id: 2, title: 'idea' }, { node_id: 9, title: 'log' }]
  const suggest = (title, list = types) => {
    const { e2nodeTitle, writeuptypeName } = parseDraftTitle(title)
    return suggestWriteuptype(list, { writeuptypeName, isLog: isLogTitle(e2nodeTitle) })
  }

  it.each([
    ['good poetry', 1],
    ['good poetry (Idea)', 2],
    ['good poetry (1)', 1],
    ['December 22, 2026', 9],
    ['December 22, 2026 (1)', 9],
    ['December 22, 2026 (idea)', 2],
  ])('%s', (title, id) => expect(suggest(title)).toBe(id))

  it('is nothing until the types are loaded', () => expect(suggest('good poetry', [])).toBeNull())
})
