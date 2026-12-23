import { urlParams, hrefWithParams, pushParams, replaceParams, onUrlChange } from './urlParams'

const at = (pathname, search = '', hash = '') => {
  window.location.pathname = pathname
  window.location.search = search
  window.location.hash = hash
  window.location.href = `http://localhost${pathname}${search}${hash}`
}

beforeEach(() => at('/title/Some+Page'))
afterEach(() => jest.restoreAllMocks())

describe('urlParams', () => {
  it('reads the current address when given nothing', () => {
    at('/', '?node_id=5&who=alice')
    expect(urlParams().text('who')).toBe('alice')
  })

  it.each([
    ['?who=alice', 'alice'],
    ['?who=two+words', 'two words'],
    ['?who=two%20words', 'two words'],
    ['?who=C%2B%2B', 'C++'],
    ['?who=Caf%C3%A9', 'Café'],
    ['?who=a%3Bb', 'a;b'],
    ['?who=first&who=second', 'first'],
    ['?node_id=1;who=alice', 'alice'],
    ['?node_id=1&amp;who=alice', 'alice'],
    ['?who=0', '0'],
    ['?who=', 'nobody'],
    ['?other=1', 'nobody'],
    ['', 'nobody']
  ])('text: %s gives %s', (search, expected) => {
    expect(urlParams(search).text('who', 'nobody')).toBe(expected)
  })

  it('takes the first alias with a value, in the order asked for', () => {
    expect(urlParams('?repare=2&old_e2node_id=1').text(['old_e2node_id', 'repare'])).toBe('1')
    expect(urlParams('?repare=2&old_e2node_id=').text(['old_e2node_id', 'repare'])).toBe('2')
    expect(urlParams('').text(['old_e2node_id', 'repare'])).toBe('')
  })

  it.each([
    ['?days=5', 5],
    ['?days=1', 1],
    ['?days=30', 30],
    ['?days=31', 30],
    ['?days=0', 2],
    ['?days=-4', 2],
    ['?days=soon', 2],
    ['?days=', 2],
    ['', 2]
  ])('number: %s gives %s', (search, expected) => {
    expect(urlParams(search).number('days', 2, { min: 1, max: 30 })).toBe(expected)
  })

  it('number: has no bounds unless asked', () => {
    expect(urlParams('?level=-3').number('level')).toBe(-3)
    expect(urlParams('?level=0').number('level', 12)).toBe(0)
  })

  it.each([
    ['?raw=1', true, true],
    ['?raw=on', true, true],
    ['?raw=0', false, false],
    ['?raw=', false, true],
    ['', false, true]
  ])('flag: %s gives %s, or %s when on by default', (search, plain, onByDefault) => {
    expect(urlParams(search).flag('raw')).toBe(plain)
    expect(urlParams(search).flag('raw', true)).toBe(onByDefault)
  })

  it('oneOf: anything not on the list gives the fallback', () => {
    const orders = ['title', 'date']
    expect(urlParams('?o=date').oneOf('o', orders)).toBe('date')
    expect(urlParams('?o=drop+table').oneOf('o', orders)).toBe('title')
    expect(urlParams('').oneOf('o', orders, '')).toBe('')
  })
})

describe('changing the address', () => {
  it('keeps the rest of the query, the page name included', () => {
    at('/', '?node_id=5&who=alice&page=3')
    expect(hrefWithParams({ page: 4 })).toBe('/?node_id=5&who=alice&page=4')
    expect(hrefWithParams({ who: 'C++ & co', page: null })).toBe('/?node_id=5&who=C%2B%2B+%26+co')
  })

  it('removes empty values, keeps 0, and sends true as 1', () => {
    at('/x', '?a=1&b=1&c=1&d=1')
    expect(hrefWithParams({ a: '', b: undefined, c: false, d: null, page: 0, raw: true })).toBe('/x?page=0&raw=1')
    expect(hrefWithParams({ a: null, b: null, c: null, d: null })).toBe('/x')
  })

  it('replaces every copy of a repeated name', () => {
    at('/x', '?a=1&a=2')
    expect(hrefWithParams({ a: 3 })).toBe('/x?a=3')
  })

  it('pushParams adds a history entry, replaceParams keeps the #fragment', () => {
    at('/x', '?edit=1&page=2', '#top')
    const push = jest.spyOn(window.history, 'pushState').mockImplementation(() => {})
    const replace = jest.spyOn(window.history, 'replaceState').mockImplementation(() => {})
    pushParams({ page: 3 })
    expect(push).toHaveBeenCalledWith({}, '', '/x?edit=1&page=3')
    replaceParams({ edit: null })
    expect(replace).toHaveBeenCalledWith({}, '', '/x?page=2#top')
    replaceParams({ edit: null }, '#advanced')
    expect(replace).toHaveBeenLastCalledWith({}, '', '/x?page=2#advanced')
  })

  it('onUrlChange hears back and forward until unsubscribed', () => {
    const heard = jest.fn()
    const stop = onUrlChange(heard)
    window.dispatchEvent(new Event('popstate'))
    stop()
    window.dispatchEvent(new Event('popstate'))
    expect(heard).toHaveBeenCalledTimes(1)
  })
})
