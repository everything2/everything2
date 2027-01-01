/**
 * Every call the client makes to the API is to an address the server has, with a method it answers.
 * The server's list is tests/fixtures/api-routes.json; after changing a route, make it again with
 * `perl tools/api-routes.pl --json` (t/526 says when it's out of date).
 */
import fs from 'fs'
import path from 'path'
import { parse } from '@babel/parser'
import traverse from '@babel/traverse'
import routes from '../tests/fixtures/api-routes.json'

const ANY = '\u0000' // a value only known when it runs
const CALLS = ['fetch', 'fetchWithErrorReporting', 'sendBeacon']

const sources = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
  const name = path.join(dir, entry.name)
  if (entry.isDirectory()) return /__(fixtures|mocks)__$/.test(name) ? [] : sources(name)
  return /\.js$/.test(name) && !/\.test\.js$/.test(name) ? [name] : []
})

// What an expression can be, as strings
const values = (node, scope) => {
  switch (node?.type) {
    case 'StringLiteral': return [node.value]
    case 'TemplateLiteral':
      return node.quasis.reduce((all, quasi, i) => {
        const next = node.expressions[i] ? values(node.expressions[i], scope) : ['']
        return all.flatMap((start) => next.map((end) => start + quasi.value.cooked + end))
      }, [''])
    case 'BinaryExpression': return values(node.left, scope).flatMap((a) => values(node.right, scope).map((b) => a + b))
    case 'ConditionalExpression': return [...values(node.consequent, scope), ...values(node.alternate, scope)]
    case 'Identifier': {
      const made = scope.getBinding(node.name)?.path
      return made?.isVariableDeclarator() && made.node.init && made.parent.kind === 'const' ? values(made.node.init, made.scope) : [ANY]
    }
    default: return [ANY]
  }
}

// The methods of the routes an address could be. A variable stuck to the end of a word is its query.
const answers = (address) => {
  const parts = address.split('?')[0].replace(new RegExp(`([^/${ANY}])${ANY}$`), '$1').replace(/\/$/, '').split('/')
  const fits = (route) => {
    const wanted = route.split('/')
    const rest = wanted.at(-1).startsWith('*')
    if (rest ? parts.length < wanted.length : parts.length !== wanted.length) return false
    return wanted.every((part, i) => {
      if (parts[i].includes(ANY) || part.startsWith('*')) return true
      if (/^:(\w+_)?id$/.test(part)) return /^\d+$/.test(parts[i])
      return part.startsWith(':') || part === parts[i]
    })
  }
  return Object.keys(routes).filter(fits).flatMap((route) => routes[route].split(' '))
}

const calls = []
const mentioned = []
beforeAll(() => {
  for (const file of sources(__dirname)) {
    const where = (node) => `${path.relative(__dirname, file)}:${node.loc.start.line}`
    traverse(parse(fs.readFileSync(file, 'utf8'), { sourceType: 'module', plugins: ['jsx'] }), {
      CallExpression({ node, scope }) {
        if (!CALLS.includes(node.callee.name || node.callee.property?.name)) return
        const given = node.arguments[1]?.properties?.find((property) => property.key?.name === 'method')
        const other = node.arguments[1] && node.arguments[1].type !== 'ObjectExpression'
        const methods = node.callee.property?.name === 'sendBeacon' ? ['POST'] : given ? values(given.value, scope) : [other ? ANY : 'GET']
        values(node.arguments[0], scope).forEach((address) => methods.forEach((method) => calls.push({ where: where(node), address, method: method.toUpperCase() })))
      },
      'StringLiteral|TemplateLiteral'({ node, scope }) {
        values(node, scope).filter((value) => /^\/api\/./.test(value)).forEach((address) => mentioned.push({ where: where(node), address }))
      },
    })
  }
})

const readable = ({ where, method = '', address }) => `${where} ${method} ${address.replaceAll(ANY, '…')}`

it('finds the calls', () => {
  expect(calls.filter(({ address }) => address.startsWith('/api/')).length).toBeGreaterThan(250)
})

it('every address is one the server has', () => {
  expect(mentioned.filter(({ address }) => !answers(address).length).map(readable)).toEqual([])
})

it('every call uses a method that address answers', () => {
  const wrong = calls.filter(({ address, method }) => /^\/api\//.test(address) && method !== ANY && answers(address).length && !answers(address).includes(method))
  expect(wrong.map(readable)).toEqual([])
})
