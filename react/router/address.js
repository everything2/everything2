/**
 * What a page address means, and what address a page has.
 *
 *   resolveAddress('/title/Tea?x=1')
 *     // { address: '/title/Tea?x=1',              the path and query
 *     //   params: { x: '1', node: 'Tea' },        what the server's page code gets
 *     //   lookup: { title: 'Tea' },               the node it opens; null for the front page
 *     //   api: '/api/pagestate?title=Tea&x=1' }   its data; null when only the server can answer
 *
 *   nodeAddress({ type: 'e2node', title: 'C++' })  // '/title/C%2B%2B'
 *
 * This mirrors Everything::HTML (_route_params_from_path, handleUserRequest) and
 * Everything::Application (canonical_path). tests/fixtures/addresses.json holds what both sides
 * must agree on: address.test.js checks this file, t/440 checks the Perl. Design:
 * docs/client-router.md.
 */

// Several nodes of these types can share a title (nodetype.restrictdupes is off), so a title
// doesn't name one of them, and they have no address made from one. t/440 checks the list.
export const SHARED_TITLE_TYPES = [
  'dbtable', 'debatecomment', 'draft', 'feedback_policy', 'license', 'mail', 'maintenance', 'node',
  'notification', 'publication_status', 'recording', 'schema', 'setting', 'writeup', 'writeup_feedback'
]

// Feeds and other pages that send a whole document of their own
const OWN_DOCUMENT_TYPES = ['fullpage', 'jsonexport', 'ticker']

// Parameters the server acts on before it shows a page: a search, a softlink, a redirect
const SERVER_PARAMS = ['op', 'match_all', 'soundex', 'lastnode_id', 'should_redirect']

// The only paths pages have. Everything else (/api, /static, /robots.txt, ...) is the server's.
const PAGE_PATH = /^\/(?:index\.pl|(?:title|e2node|node|user|s)(?:\/.*)?)?$/

// '+' is a space, then each %XX is decoded once. Throws on codes that aren't UTF-8.
const decode = (text) => text.replace(/\+/g, ' ')
  .replace(/(?:%[0-9a-f]{2})+/gi, (codes) => decodeURIComponent(codes))

// In order: the first match wins
const ROUTES = [
  [/^\/user\/(.+?)\/writeups\/(.+?)\/?$/, (author, node) => ({ author: decode(author), node: decode(node), type: 'writeup' })],
  [/^\/user\/(.+?)\/writeups\/?$/, (user) => ({ usersearch: decode(user), node: 'everything user search', type: 'superdoc' })],
  [/^\/user\/(.+?)\/?$/, (user) => ({ node: decode(user), type: 'user' })],
  [/^\/s\/([^/]+)\/?$/, (code) => ({ type: 'fullpage', node: 'Short URL Lookup', short_string: decode(code) })],
  [/^\/(?:title|e2node)\/(.+?)\/?$/, (node) => ({ node: decode(node) })],
  [/^\/node\/(\d+)\/(\w+)\/?$/, (id, displaytype) => ({ node_id: id, displaytype })],
  [/^\/node\/(\d+)\/?$/, (id) => ({ node_id: id })],
  [/^\/node\/([^\d/][^/]*)\/?$/, (node) => ({ node: decode(node) })],
  [/^\/node\/([^/]*[^\d/][^/]*)\/(.+?)\/?$/, (type, node) => ({ type: decode(type), node: decode(node) })]
]

const paramsFromPath = (path) => {
  for (const [pattern, params] of ROUTES) {
    const match = path.match(pattern)
    if (match) return params(...match.slice(1))
  }
  return {}
}

// A name given more than once has a list of values, otherwise it's a string
const paramsFromQuery = (search) => {
  const values = new Map()
  for (const pair of search.replace(/^\?/, '').split(/[&;]/)) {
    const [name, ...value] = pair.split('=')
    const key = decode(name)
    if (key) values.set(key, [...(values.get(key) || []), decode(value.join('='))])
  }
  return Object.fromEntries([...values].map(([name, list]) => [name, list.length > 1 ? list : list[0]]))
}

// A node named in the query counts, not the one in the path
export const routeParams = (path, search = '') => {
  const query = paramsFromQuery(search)
  return 'node' in query || 'node_id' in query ? query : { ...query, ...paramsFromPath(path) }
}

const first = (value) => (Array.isArray(value) ? value[0] : value)

// Everything::Application::cleanNodeName
const cleanTitle = (title) => (title === '?' ? '' : title.replace(/[[\]|<>]/g, '').replace(/&quot;/g, '"'))

// '0' counts as missing on the server
const given = (value) => value !== undefined && value !== '' && value !== '0'

const lookupFor = (params) => {
  const node = first(params.node)
  if (given(node)) {
    const title = cleanTitle(node)
    if (!title) return null
    const lookup = { title }
    if ('type' in params) lookup.type = params.type
    if (first(params.type) === 'writeup' && 'author' in params) lookup.author = first(params.author)
    return lookup
  }
  const id = first(params.node_id)
  return given(id) ? { node_id: id } : null
}

const query = (pairs) => pairs.map((pair) => pair.map(encodeURIComponent).join('=')).join('&')

// The front page (no lookup) is left to the server: guests and members get different ones, and
// /api/pagestate only knows the members' one.
const apiFor = (params, lookup) => {
  if (!lookup || SERVER_PARAMS.some((name) => name in params)) return null
  if (first(params.displaytype) && first(params.displaytype) !== 'display') return null

  const { node_id: id, title, type } = lookup
  let names
  if (id !== undefined) {
    if (!/^\d+$/.test(id)) return null
    names = [['node_id', id]]
  } else {
    // /api/pagestate takes one type, and would read a ?title= of the page's own as the node's
    if (Array.isArray(type) || type === '' || 'title' in params) return null
    // The server finds a type by its name in any case
    const kind = type?.toLowerCase()
    if (SHARED_TITLE_TYPES.includes(kind) || OWN_DOCUMENT_TYPES.includes(kind)) return null
    names = type === undefined ? [['title', title]] : [['title', title], ['type', type]]
  }

  const used = id !== undefined ? ['node', 'node_id'] : ['node', 'node_id', 'type']
  const rest = Object.entries(params).filter(([name]) => !used.includes(name))
    .flatMap(([name, value]) => [].concat(value).map((each) => [name, each]))
  return `/api/pagestate?${query([...names, ...rest])}`
}

// null when the address isn't a page of this site, or can't be read
export const resolveAddress = (href, here = window.location.href) => {
  try {
    const url = new URL(href, here)
    if (url.origin !== new URL(here).origin || !PAGE_PATH.test(url.pathname)) return null
    const params = routeParams(url.pathname, url.search)
    const lookup = lookupFor(params)
    return { address: url.pathname + url.search, params, lookup, api: apiFor(params, lookup) }
  } catch (e) {
    return null
  }
}

// Everything::Application::rewriteCleanEscape: a lone space between words is written '+'
const encode = (text) => encodeURIComponent(text)
  .replace(/[!'()*]/g, (mark) => `%${mark.charCodeAt(0).toString(16).toUpperCase()}`)
  .replace(/(?:%20)+/g, (run, at, all) => (run === '%20' && at > 0 && at + 3 < all.length ? '+' : run))

// A node's own address, as canonical_path gives it. The title is the stored one, entities and
// all, and author is a username. The two front pages, which are '/', can't be told apart here.
export const nodeAddress = ({ node_id: id, type, title, author }) => {
  // Browsers take a last part of "." or ".." for a folder, so those titles go by id
  if (title === '.' || title === '..') return `/node/${id}`
  if (type === 'e2node') return `/title/${encode(title)}`
  if (type === 'user') return `/user/${encode(title)}`
  if ((type === 'writeup' || type === 'draft') && author) {
    // "tea (thing)" is at .../writeups/tea
    const name = type === 'writeup' ? title.replace(/ \([^)]*\)$/, '') : title
    return `/user/${encode(author)}/writeups/${encode(name)}`
  }
  if (type && given(title) && !SHARED_TITLE_TYPES.includes(type)) return `/node/${type}/${encode(title)}`
  return `/node/${id}`
}
