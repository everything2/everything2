import { createNavigator } from './navigator'

const ORIGIN = 'http://localhost'

// The tests have a stand-in for window.location, which jsdom's history doesn't move. This is the
// browser's side: a list of entries, an address, and popstate on back and forward.
const browse = (start) => {
  const entries = [{ state: null, url: new URL(start, ORIGIN) }]
  let at = 0
  const arrive = () => {
    const { href, origin, pathname, search, hash } = entries[at].url
    Object.assign(window.location, { href, origin, pathname, search, hash })
  }
  const history = {
    scrollRestoration: 'auto',
    get state() { return entries[at].state },
    pushState: (state, title, url) => {
      entries.splice(at + 1, Infinity, { state, url: new URL(url, entries[at].url) })
      at++
      arrive()
    },
    replaceState: (state, title, url) => {
      entries[at] = { state, url: url ? new URL(url, entries[at].url) : entries[at].url }
      arrive()
    }
  }
  const go = (by) => {
    at += by
    arrive()
    window.dispatchEvent(new PopStateEvent('popstate', { state: entries[at].state }))
  }
  delete window.history
  Object.defineProperty(window, 'history', { configurable: true, value: history })
  arrive()
  return { back: () => go(-1), forward: () => go(1), addresses: () => entries.map(({ url }) => url.pathname + url.search + url.hash) }
}

const page = (title, more) => ({ title, node_id: '7', contentData: { type: 'e2node' }, ...more })

// Every request waits until the test answers it
let requests
const answer = async (body, { api = requests.length - 1, ok = true } = {}) => {
  requests[api].resolve({ ok, json: async () => body })
  await settle()
}
const settle = async () => { for (let i = 0; i < 10; i++) await Promise.resolve() }

const click = (html, options = {}) => {
  document.body.innerHTML = html
  const event = new MouseEvent('click', { bubbles: true, cancelable: true, ...options })
  // Nothing here follows links, so whatever the navigator leaves alone goes nowhere
  document.body.querySelector('[data-click], a').dispatchEvent(event)
  return event.defaultPrevented
}

let browser, showPage, loadPage, navigator, stop
const shown = () => showPage.mock.calls.map(([each]) => each.title)

beforeEach(() => {
  requests = []
  global.fetch = jest.fn((api, { signal }) => new Promise((resolve, reject) => {
    requests.push({ api, signal, resolve, reject })
    signal.addEventListener('abort', () => reject(new Error('aborted')))
  }))
  window.scrollTo = jest.fn((x, y) => { window.scrollX = x; window.scrollY = y })
  window.scrollTo(0, 0)
  window.e2 = {}
  document.body.innerHTML = ''
  browser = browse('/title/Start')
  showPage = jest.fn()
  loadPage = jest.fn()
  navigator = createNavigator({ showPage, loadPage })
  stop = navigator.start()
})

afterEach(() => {
  stop()
  document.cookie = 'lastnode_id=; max-age=0'
  delete window.history
})

describe('going to a page', () => {
  it('gets its data, then changes the address, then shows it', async () => {
    showPage.mockImplementation(() => expect(window.location.pathname).toBe('/title/Tea'))
    navigator.navigate('/title/Tea?x=1')
    expect(requests[0].api).toBe('/api/pagestate?title=Tea&x=1')
    expect(window.location.pathname).toBe('/title/Start')

    await answer(page('Tea'))
    expect(browser.addresses()).toEqual(['/title/Start', '/title/Tea?x=1'])
    expect(showPage).toHaveBeenCalledWith(page('Tea', { node_id: 7 }), '/title/Tea?x=1')
    expect(loadPage).not.toHaveBeenCalled()
  })

  it('can replace the entry it is on, and does for the address it is on', async () => {
    navigator.navigate('/title/Tea', { replace: true })
    await answer(page('Tea'))
    expect(browser.addresses()).toEqual(['/title/Tea'])
    navigator.navigate('/title/Tea')
    await answer(page('Tea again'))
    expect(browser.addresses()).toEqual(['/title/Tea'])
    expect(shown()).toEqual(['Tea', 'Tea again'])
  })

  it('starts at the top, or at the #section once the page is drawn', async () => {
    window.scrollTo(0, 500)
    navigator.navigate('/title/Tea')
    await answer(page('Tea'))
    expect(window.scrollY).toBe(0)

    const section = document.createElement('a')
    section.name = "O'Brien"
    section.scrollIntoView = jest.fn()
    showPage.mockImplementation(async () => document.body.append(section))
    navigator.navigate("/title/Coffee#O'Brien")
    await answer(page('Coffee'))
    expect(section.scrollIntoView).toHaveBeenCalledTimes(1)
    expect(browser.addresses().pop()).toBe("/title/Coffee#O'Brien")
  })

  it.each(['/', '/api/nodes/5', '/static/x.png', '/user/root/writeups/Tea', '/node/5?displaytype=edit', '/node/ticker/Feed',
    'https://example.com/title/Tea', '/title/Start#section'])('leaves %s to the browser', (href) => {
    navigator.navigate(href)
    navigator.navigate(href, { replace: true })
    expect(fetch).not.toHaveBeenCalled()
    expect(loadPage.mock.calls).toEqual([[href, 'assign'], [href, 'replace']])
  })
})

describe('when the page cannot be had this way', () => {
  it.each([
    ['the API declines', { success: 0, error: 'node not found' }, {}],
    ['it needs signing in', { success: 0, error: 'not available', status: 302, redirect: '/node/superdoc/login', login_required: 1 }, {}],
    ['it is a feed', { node_id: 5, title: 'Feed' }, {}],
    ['the site has a new version', page('Tea', { lastCommit: 'abc' }), {}],
    ['the server fails', page('Tea'), { ok: false }],
    ['there is no answer at all', null, {}]
  ])('%s: loads it instead', async (reason, body, options) => {
    navigator.navigate('/title/Tea')
    await answer(body, options)
    expect(loadPage.mock.calls).toEqual([['/title/Tea', 'assign']])
    expect(showPage).not.toHaveBeenCalled()
    expect(browser.addresses()).toEqual(['/title/Start'])
  })

  it('the network fails: loads it instead', async () => {
    navigator.navigate('/title/Tea', { replace: true })
    requests[0].reject(new TypeError('Failed to fetch'))
    await settle()
    expect(loadPage.mock.calls).toEqual([['/title/Tea', 'replace']])
  })

  it('drawing it fails: loads the address it is at by now', async () => {
    showPage.mockRejectedValue(new Error('broken'))
    navigator.navigate('/title/Tea')
    await answer(page('Tea'))
    expect(loadPage.mock.calls).toEqual([[`${ORIGIN}/title/Tea`, 'reload']])
  })
})

describe('changing one\'s mind', () => {
  it('only the last page asked for is shown, whichever arrives first', async () => {
    navigator.navigate('/title/Slow')
    navigator.navigate('/title/Fast')
    expect(requests[0].signal.aborted).toBe(true)
    await answer(page('Fast'))
    await answer(page('Slow'), { api: 0 })
    expect(shown()).toEqual(['Fast'])
    expect(browser.addresses()).toEqual(['/title/Start', '/title/Fast'])
    expect(loadPage).not.toHaveBeenCalled()
  })

  it('an answer that got through before the cancelling is dropped too', async () => {
    global.fetch.mockImplementationOnce(() => new Promise((resolve) => requests.push({ resolve })))
    navigator.navigate('/title/Slow')
    navigator.navigate('/title/Fast')
    await answer(page('Slow'), { api: 0 })
    await answer(page('Fast'))
    expect(shown()).toEqual(['Fast'])
  })

  it('going back while a page is on its way stops it', async () => {
    navigator.navigate('/title/One')
    await answer(page('One'))
    navigator.navigate('/title/Two')
    browser.back()
    expect(requests[1].signal.aborted).toBe(true)
    await answer(page('Start'))
    expect(shown()).toEqual(['One', 'Start'])
  })

  it('back, then forward again before it arrives: the page is already there', async () => {
    navigator.navigate('/title/One')
    await answer(page('One'))
    browser.back()
    browser.forward()
    await settle()
    expect(requests).toHaveLength(2)
    expect(requests[1].signal.aborted).toBe(true)
    expect(shown()).toEqual(['One'])
    expect(loadPage).not.toHaveBeenCalled()
  })
})

describe('back and forward', () => {
  it('shows the page again, where it was scrolled to', async () => {
    window.scrollTo(0, 300)
    navigator.navigate('/title/One')
    await answer(page('One'))
    expect(window.history.scrollRestoration).toBe('manual')
    window.scrollTo(0, 800)

    browser.back()
    expect(requests[1].api).toBe('/api/pagestate?title=Start')
    await answer(page('Start'))
    expect(window.scrollY).toBe(300)

    browser.forward()
    await answer(page('One'))
    expect(window.scrollY).toBe(800)
    expect(shown()).toEqual(['One', 'Start', 'One'])
    expect(browser.addresses()).toEqual(['/title/Start', '/title/One'])
  })

  it('reloads when the page there is not one it can show', async () => {
    browser = browse('/')
    stop()
    stop = navigator.start()
    navigator.navigate('/title/One')
    await answer(page('One'))
    browser.back()
    expect(loadPage.mock.calls).toEqual([[`${ORIGIN}/`, 'reload']])
    expect(requests).toHaveLength(1)
  })

  it('reloads when the data does not come', async () => {
    navigator.navigate('/title/One')
    await answer(page('One'))
    browser.back()
    await answer({ success: 0 })
    expect(loadPage.mock.calls).toEqual([[`${ORIGIN}/title/Start`, 'reload']])
  })

  it('leaves a #section and the page\'s own parameters to the page', () => {
    const pageListens = jest.fn()
    window.addEventListener('popstate', pageListens)
    window.history.pushState(null, '', '#section')
    browser.back()
    browser.forward()
    browser.back()
    // pushParams, once it keeps the entry's state
    window.history.pushState(window.history.state, '', '?page=2')
    browser.back()
    browser.forward()
    window.removeEventListener('popstate', pageListens)
    expect(pageListens).toHaveBeenCalledTimes(5)
    expect(fetch).not.toHaveBeenCalled()
    expect(loadPage).not.toHaveBeenCalled()
  })

  it('does not tell the page being left about the new address', async () => {
    navigator.navigate('/title/One')
    await answer(page('One'))
    const pageListens = jest.fn()
    window.addEventListener('popstate', pageListens)
    browser.back()
    window.removeEventListener('popstate', pageListens)
    expect(pageListens).not.toHaveBeenCalled()
  })

  it('gives an entry it did not make a number, so returning to it works', async () => {
    window.history.pushState({}, '', '/title/Start?page=2')
    navigator.navigate('/title/One')
    await answer(page('One'))
    browser.back()
    expect(requests[1].api).toBe('/api/pagestate?title=Start&page=2')
    await answer(page('Start, page 2'))
    browser.back()
    await answer(page('Start'))
    expect(shown()).toEqual(['One', 'Start, page 2', 'Start'])
  })

  it('hands scrolling back to the browser on the way out', async () => {
    navigator.navigate('/title/One')
    await answer(page('One'))
    window.dispatchEvent(new Event('pagehide'))
    expect(window.history.scrollRestoration).toBe('auto')
  })
})

describe('clicks', () => {
  it('follows a link to a page, also from something inside it', async () => {
    expect(click('<a href="http://localhost/title/Tea"><b data-click>Tea</b></a>')).toBe(true)
    await answer(page('Tea'))
    expect(shown()).toEqual(['Tea'])
  })

  it.each([
    ['ctrl', { ctrlKey: true }], ['cmd', { metaKey: true }], ['shift', { shiftKey: true }], ['alt', { altKey: true }], ['the middle button', { button: 1 }]
  ])('leaves a click with %s alone', (name, options) => {
    expect(click('<a href="http://localhost/title/Tea">Tea</a>', options)).toBe(false)
    expect(fetch).not.toHaveBeenCalled()
  })

  it.each([
    '<a href="http://localhost/title/Tea" target="_blank">new tab</a>',
    '<a href="http://localhost/title/Tea" download>download</a>',
    '<a href="https://example.com/title/Tea">elsewhere</a>',
    '<a href="http://localhost/api/nodes/5">api</a>',
    '<a href="http://localhost/">home</a>',
    '<a href="http://localhost/title/Start#section">section</a>',
    '<a href="http://localhost/title/Start#">top</a>',
    '<a name="here">not a link</a>',
    '<b data-click>not a link at all</b>'
  ])('leaves %s alone', (html) => {
    expect(click(html)).toBe(false)
    expect(fetch).not.toHaveBeenCalled()
    expect(loadPage).not.toHaveBeenCalled()
  })

  it('leaves a click alone that something else has dealt with', () => {
    const deal = (event) => event.preventDefault()
    document.body.addEventListener('click', deal)
    click('<a href="http://localhost/title/Tea">Tea</a>')
    document.body.removeEventListener('click', deal)
    expect(fetch).not.toHaveBeenCalled()
  })

  it('lets the server make a softlink', () => {
    document.cookie = 'lastnode_id=5'
    expect(click('<a href="http://localhost/title/Tea">Tea</a>')).toBe(false)
    expect(fetch).not.toHaveBeenCalled()
  })

  it('stops when told to', () => {
    stop()
    expect(click('<a href="http://localhost/title/Tea">Tea</a>')).toBe(false)
    expect(fetch).not.toHaveBeenCalled()
  })
})
