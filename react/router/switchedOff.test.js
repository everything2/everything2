import fs from 'fs'
import path from 'path'

// The client router isn't in use yet (docs/client-router.md), so nobody should be downloading it.
// Follows every import from index.js. Delete this test when it's switched on.
const react = path.resolve(__dirname, '..')

const shippedFrom = (file, found = new Set()) => {
  if (found.has(file)) return found
  found.add(file)
  const code = fs.readFileSync(file, 'utf8').replace(/^\s*(?:\/\/|\/?\*).*$/gm, '')
  for (const [, name] of code.matchAll(/(?:from|import|import\(|require\()\s*(?:\/\*.*?\*\/\s*)?['"](\.[^'"]+)['"]/g)) {
    const target = path.resolve(path.dirname(file), name)
    const match = [target, `${target}.js`, path.join(target, 'index.js')].find((each) => fs.existsSync(each) && fs.statSync(each).isFile())
    if (!match) throw new Error(`${file} imports ${name}, which isn't there`)
    if (match.endsWith('.js')) shippedFrom(match, found)
  }
  return found
}

it('nothing that ships imports the client router', () => {
  const shipped = [...shippedFrom(path.join(react, 'index.js'))].map((file) => path.relative(react, file))
  // Through both kinds of import: a direct one, and one that is loaded when needed
  expect(shipped).toEqual(expect.arrayContaining(['components/PageLayout.js', 'components/Documents/Writeup.js']))
  expect(shipped.length).toBeGreaterThan(300)
  expect(shipped.filter((file) => file.startsWith('router/') || file === 'hooks/useDocumentMeta.js')).toEqual([])
})
