/**
 * The rich-text editor stays out of main.bundle.js (#4608)
 *
 * Every visitor downloads the main bundle, and TipTap and ProseMirror would nearly double it. What
 * goes in it is whatever index.js reaches through plain imports; anything behind import() is a file
 * of its own. This follows the plain imports the way webpack does and fails, naming the chain, if
 * one of them leads to the editor. It reads the source, so no build is needed.
 *
 * If it fails: show the editor with LazyWriteupEditor, or load the new component with
 * lazy(() => import(...)) as DocumentComponent.js does.
 */
const fs = require('fs')
const path = require('path')
const { parse } = require('@babel/parser')

const EDITOR_PACKAGE = /^(@tiptap\/|prosemirror-)/
// Comments that make webpack send an import() to everyone after all
const SENT_TO_EVERYONE = /webpackMode:\s*["']eager["']|webpackPrefetch:\s*(true|\d)|webpackPreload:\s*(true|\d)/

const show = (file) => path.relative(__dirname, file)

function resolveOurs(from, request) {
  const base = path.resolve(path.dirname(from), request)
  const found = [base, `${base}.js`, `${base}.jsx`, path.join(base, 'index.js')]
    .find((file) => fs.existsSync(file) && fs.statSync(file).isFile())
  if (!found) throw new Error(`${show(from)} imports "${request}", which this test can't find`)
  return found
}

/** What a file imports: { now: loaded with it, later: through import() } */
function importsOf(file, source = fs.readFileSync(file, 'utf8')) {
  const imports = { now: [], later: [] }
  if (!/\.jsx?$/.test(file)) return imports // a stylesheet

  const visit = (node) => {
    if (Array.isArray(node)) return node.forEach(visit)
    if (!node || typeof node.type !== 'string') return undefined
    if (/^(Import|ExportNamed|ExportAll)Declaration$/.test(node.type) && node.source) {
      imports.now.push(node.source.value)
    } else if (node.type === 'CallExpression' && node.callee.name === 'require' && node.arguments[0]?.type === 'StringLiteral') {
      imports.now.push(node.arguments[0].value)
    } else if (node.type === 'CallExpression' && node.callee.type === 'Import') {
      const [target] = node.arguments
      const forEveryone = SENT_TO_EVERYONE.test(source.slice(node.start, node.end))
      imports[forEveryone ? 'now' : 'later'].push(target.value)
    }
    return Object.values(node).forEach((child) => {
      if (child && typeof child === 'object') visit(child)
    })
  }
  visit(parse(source, { sourceType: 'module', plugins: ['jsx'] }).program)
  return imports
}

/** Every file and package that comes along with a file, each with the chain of imports to it */
function bundleOf(entry) {
  const files = new Map([[entry, [show(entry)]]])
  const packages = new Map()
  for (const [file, chain] of files) { // a Map being looped over also visits what is added to it
    for (const request of importsOf(file).now) {
      if (request.startsWith('.')) {
        const target = resolveOurs(file, request)
        if (!files.has(target)) files.set(target, [...chain, show(target)])
      } else if (!packages.has(request)) {
        packages.set(request, [...chain, request])
      }
    }
  }
  return { files, packages }
}

const editorChains = ({ packages }) => [...packages]
  .filter(([name]) => EDITOR_PACKAGE.test(name))
  .map(([, chain]) => chain.join('\n    -> '))

describe('main bundle', () => {
  const main = bundleOf(path.join(__dirname, 'index.js'))

  it('does not include the rich-text editor', () => {
    const chains = editorChains(main)
    if (chains.length) {
      throw new Error(
        'The rich-text editor is back in main.bundle.js, so every guest would download it.\n' +
        'Break one of these chains with LazyWriteupEditor or lazy(() => import(...)):\n\n    ' +
        chains.join('\n\n    '))
    }
  })

  it('includes the pages it should, so the check above has looked at them', () => {
    const files = [...main.files.keys()].map(show)
    expect(files).toEqual(expect.arrayContaining([
      'components/Documents/Writeup.js', 'components/Documents/E2Node.js', 'components/Documents/Draft.js',
      'components/E2NodeDisplay.js', 'components/LazyWriteupEditor.js', 'components/WriteupEditorPlaceholder.js'
    ]))
    expect([...main.packages.keys()]).toEqual(expect.arrayContaining(['react', 'react-dom/client']))
  })

  it.each(['Document', 'Usergroup'])('the %s page, which most visitors only read, does not include it either', (page) => {
    expect(editorChains(bundleOf(path.join(__dirname, `components/Documents/${page}.js`)))).toEqual([])
  })

  it('the check knows the editor when it sees it', () => {
    expect(editorChains(bundleOf(path.join(__dirname, 'components/InlineWriteupEditor.js')))).not.toHaveLength(0)
  })

  it.each([
    ['import x from "a"', 'now'],
    ['import "a"', 'now'],
    ['export { x } from "a"', 'now'],
    ['export * from "a"', 'now'],
    ['const x = require("a")', 'now'],
    ['const x = lazy(() => import("a"))', 'later'],
    ['import(/* webpackChunkName: "x" */ "a")', 'later'],
    ['import(/* webpackMode: "eager" */ "a")', 'now'],
    ['import(/* webpackPrefetch: true */ "a")', 'now']
  ])('reads %s', (source, when) => {
    expect(importsOf('test.js', source)).toEqual({ now: [], later: [], [when]: ['a'] })
  })
})
