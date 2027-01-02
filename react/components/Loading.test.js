import fs from 'fs'
import path from 'path'
import React from 'react'
import { render, screen } from '@testing-library/react'
import Loading from './Loading'

it.each([
  [<Loading key="1" />, 'Loading...', 'P', 'loading'],
  [<Loading key="2" what="polls" as="div" className="poll-directory__loading" />, 'Loading polls...', 'DIV', 'loading poll-directory__loading'],
])('says what it waits for, to screen readers too', (element, text, tag, className) => {
  render(element)
  const shown = screen.getByRole('status')
  expect(shown).toHaveTextContent(text)
  expect(shown.tagName).toBe(tag)
  expect(shown).toHaveClass(className, { exact: true })
})

// Text on a button and the only choice in a list stay as they are
it('is what every page uses', () => {
  const sources = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const file = path.join(dir, entry.name)
    if (entry.isDirectory()) return sources(file)
    return /\.js$/.test(entry.name) && !/\.test\.js$/.test(entry.name) ? [file] : []
  })
  const own = sources(__dirname).filter((file) => /<(?!option)\w+[^<>]*>[^<>]*Loading[^<>{}]*\.\.\.\s*</.test(fs.readFileSync(file, 'utf8')))
  expect(own.map((file) => path.relative(__dirname, file))).toEqual(['EditorLoading.js']) // it has buttons, too
})
