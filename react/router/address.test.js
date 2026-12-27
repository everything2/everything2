import React from 'react'
import fs from 'fs'
import path from 'path'
import { render } from '@testing-library/react'
import LinkNode from '../components/LinkNode'
import { parseLinksToHtml } from '../utils/linkParser'
import { resolveAddress, routeParams, nodeAddress, SHARED_TITLE_TYPES } from './address'
import fixture from '../../tests/fixtures/addresses.json'

const HERE = 'https://everything2.com/title/Here'
const resolve = (href) => resolveAddress(href, HERE)

// What the browser asks for when this address is clicked
const asked = (href) => {
  const url = new URL(href, HERE)
  return url.pathname + url.search
}

// t/440_client_router_addresses.t checks the server against the same list
describe('addresses mean what they mean to the server', () => {
  it.each(fixture.addresses)('$address', ({ address, params, lookup, api }) => {
    const [pathname, ...search] = address.split('?')
    expect(routeParams(pathname, search.join('?'))).toEqual(params)
    // An address that opens nothing may also be one the client doesn't recognise
    const page = resolve(address)
    expect(page?.lookup ?? null).toEqual(lookup)
    expect(page?.api ?? null).toBe(api)
  })

  it('knows the types whose titles are shared', () => {
    expect(SHARED_TITLE_TYPES).toEqual(fixture.sharedTitleTypes)
  })
})

// The address and the link name the same thing. What they name is a node's stored title, so
// entities in it count as they are.
const names = ({ type, title, author }, address) => {
  const params = resolve(address)?.params || {}
  const wanted = type === 'writeup' ? title.replace(/ \([^)]*\)$/, '') : title
  return resolve(address)?.lookup !== null && params.node === wanted && params.author === (type === 'writeup' ? author : undefined)
}

describe('nodes', () => {
  it.each(fixture.nodes)('$type $title', (node) => {
    const { type, title, author, address, link, api, misses = [], serverFinds = [] } = node
    const own = nodeAddress({ node_id: '{id}', type, title, author })
    expect(own).toBe(address)

    const props = author ? { author, title: title.replace(/ \([^)]*\)$/, '') } : { title, type: type === 'e2node' ? undefined : type }
    const { container } = render(<LinkNode {...props} />)
    expect(asked(container.querySelector('a').getAttribute('href'))).toBe(link)

    expect(resolve(address.replace('{id}', '55')).api).toBe(api && api.replace('{id}', '55'))
    if (type === 'draft') return
    if (!address.includes('{id}')) expect(names(node, asked(address))).toBe(!misses.includes('address'))
    expect(names(node, link)).toBe(!misses.includes('link') && !serverFinds.includes('link'))
  })

  it.each([
    ['[C++]', { title: 'C++' }],
    ['[c:\\windows]', { title: 'c:\\windows' }],
    ['[router user[user]]', { title: 'router user', type: 'user' }],
    ['[gods[usergroup]|the gods]', { title: 'gods', type: 'usergroup' }],
    ["[Everything's Best Users[superdoc]]", { title: "Everything's Best Users", type: 'superdoc' }],
    ['[tea[by a+b]]', { title: 'tea', type: 'writeup', author: 'a+b' }]
  ])('a link in a writeup opens what it names: %s', (text, lookup) => {
    const { container } = render(<div dangerouslySetInnerHTML={{ __html: parseLinksToHtml(text) }} />)
    expect(resolve(container.querySelector('a').getAttribute('href')).lookup).toEqual(lookup)
  })

  it('a node with no title or author of use is at its number', () => {
    expect(nodeAddress({ node_id: 5 })).toBe('/node/5')
    expect(['.', '..', '...'].map((title) => nodeAddress({ node_id: 5, type: 'e2node', title }))).toEqual(['/node/5', '/node/5', '/title/...'])
    expect(nodeAddress({ node_id: 5, type: 'superdoc', title: '' })).toBe('/node/5')
    expect(nodeAddress({ node_id: 5, type: 'writeup', title: 'Tea (idea)' })).toBe('/node/5')
  })
})

describe('addresses that are not for the client', () => {
  // Everything Apache answers itself is named in its configuration
  const apache = fs.readFileSync(path.resolve(__dirname, '../../etc/templates/apache2.conf.erb'), 'utf8')
  const served = [...apache.matchAll(/^\s*ProxyPass (\/\S+) !$/gm)].map((match) => match[1])

  it('reads the list of paths Apache serves', () => {
    expect(served).toEqual(expect.arrayContaining(['/static', '/robots.txt', '/sitemap.xml', '/stylesheet']))
  })

  it.each([
    ...served.flatMap((each) => [each, `${each}/x`]),
    '/api/pagestate', '/api/nodes/5', '/health', '/health.pl', '/titles/Tea', '/nodes/5', '/no/such/page'
  ])('%s', (address) => {
    expect(resolve(address)).toBeNull()
    expect(resolve(`${address}?node_id=123`)).toBeNull()
  })

  it.each([
    'https://example.com/title/Tea', 'http://everything2.com/title/Tea', '//title/Tea', 'https://www.everything2.com/title/Tea',
    'mailto:root@everything2.com', 'javascript:void(0)', 'https://', 'blob:https://everything2.com/title/Tea'
  ])('another site or scheme: %s', (href) => {
    expect(resolve(href)).toBeNull()
  })

  it.each(['/title/caf%E9', '/title/%ED%A0%80', '/title/Tea?x=%FF'])('codes that are not UTF-8: %s', (address) => {
    expect(resolve(address)).toBeNull()
  })

  it('a title of dots, which browsers take for a folder', () => {
    expect(resolve('/title/..')).toMatchObject({ address: '/', lookup: null, api: null })
    expect(resolve('/title/%2e')).toMatchObject({ address: '/title/', lookup: null, api: null })
  })
})

it('takes relative and full addresses, and leaves the #section out', () => {
  const tea = { address: '/title/Tea?x=1', api: '/api/pagestate?title=Tea&x=1' }
  expect(resolve('https://everything2.com/title/Tea?x=1#top')).toMatchObject(tea)
  expect(resolve('Tea?x=1')).toMatchObject(tea)
})
