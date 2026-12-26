/**
 * Moving between pages without reloading: fetches a page's data from /api/pagestate and hands it
 * over to be shown. NOT IN USE YET: nothing that ships imports this. docs/client-router.md says
 * how to switch it on, and what has to happen first.
 *
 *   const navigator = createNavigator({ showPage })
 *   const stop = navigator.start()                 // links and back/forward
 *   navigator.navigate('/title/Tea')               // from code; { replace: true } to replace
 *
 * showPage(page, address) draws the page and may return a promise for when it's on screen. By
 * then window.location is already the new page's.
 *
 * Whatever can't be done here is an ordinary page load: an address that isn't a page's, a page
 * the API declines to give (missing, not allowed, a redirect, a feed), and any error.
 */
import { resolveAddress } from './address'
import { normalizeIntKeys } from '../utils/normalizeE2'

const here = () => window.location.pathname + window.location.search

// how: 'assign', 'replace' or 'reload'
const loadPageFully = (href, how) => {
  if (how === 'reload') window.location.reload()
  else window.location[how](href)
}

// A click the browser would follow in this tab
const followedHere = (event, link) =>
  event.button === 0 && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey &&
  !event.defaultPrevented && !link.isContentEditable &&
  (!link.target || link.target === '_self') && !link.hasAttribute('download')

// Only a page load makes the softlink a click from an e2node asks for (utils/softlinkCookie.js)
const softlinkWaiting = () => /(?:^|;\s*)lastnode_id=[1-9]/.test(document.cookie)

const pageFor = (href) => {
  const page = resolveAddress(href)
  if (!page || !page.api || softlinkWaiting()) return null
  // "#section" on the page we're on is the browser's
  if (href.includes('#') && page.address === here()) return null
  return page
}

const fetchPage = async (api, signal) => {
  const response = await fetch(api, { signal, credentials: 'same-origin', headers: { Accept: 'application/json' } })
  const page = await response.json()
  if (!response.ok || !page.contentData?.type) throw new Error('No page here')
  // The site has been updated since this tab was opened
  if (page.lastCommit !== window.e2?.lastCommit) throw new Error('New version')
  return normalizeIntKeys(page)
}

// The #section, or the top
const scrollToStart = () => {
  let section
  try {
    const name = decodeURIComponent(window.location.hash.slice(1))
    section = name && (document.getElementById(name) || document.getElementsByName(name)[0])
  } catch (e) { /* not a name */ }
  if (section) section.scrollIntoView()
  else window.scrollTo(0, 0)
}

export const createNavigator = ({ showPage, loadPage = loadPageFully }) => {
  // Each history entry this makes has a number of its own, also after a reload
  const session = Date.now()
  let made = 0
  const newVisit = () => `${session}.${++made}`

  let shown = { visit: newVisit(), address: here() }
  let request = null
  const scrolls = new Map()

  const cancel = () => {
    if (request) request.abort()
    request = null
  }

  // arrive() updates the history entry once the data is here; giveUp() loads the page instead
  const open = async ({ address, api }, visit, { arrive, giveUp, scroll }) => {
    cancel()
    const mine = request = new AbortController()
    let page
    try {
      page = await fetchPage(api, mine.signal)
    } catch (e) {
      if (request === mine) giveUp()
      return
    }
    if (request !== mine) return
    request = null

    scrolls.set(shown.visit, [window.scrollX, window.scrollY])
    window.history.scrollRestoration = 'manual'
    arrive()
    shown = { visit, address }
    try {
      await showPage(page, address)
    } catch (e) {
      loadPage(window.location.href, 'reload')
      return
    }
    if (shown.visit === visit) scroll()
  }

  const go = (href, page, replace) => {
    const visit = newVisit()
    const how = replace || page.address === here() ? 'replace' : 'assign'
    return open(page, visit, {
      arrive: () => window.history[how === 'replace' ? 'replaceState' : 'pushState']({ visit }, '', href),
      giveUp: () => loadPage(href, how),
      scroll: scrollToStart
    })
  }

  const navigate = (href, { replace = false } = {}) => {
    const page = pageFor(href)
    if (page) return go(href, page, replace)
    loadPage(href, replace ? 'replace' : 'assign')
    return Promise.resolve()
  }

  const onClick = (event) => {
    const link = event.target.closest?.('a[href]')
    if (!link || !followedHere(event, link)) return
    const page = pageFor(link.href)
    if (!page) return
    event.preventDefault()
    go(link.href, page, false)
  }

  // Back and forward: the address has already changed, the page hasn't
  const onPopState = (event) => {
    cancel()
    const known = event.state?.visit
    // A #section, or parameters the page changed itself: the page deals with it
    if (known ? known === shown.visit : here() === shown.address) return
    // The page being left mustn't read the new address as its own parameters (onUrlChange)
    event.stopImmediatePropagation()

    const giveUp = () => loadPage(window.location.href, 'reload')
    const page = resolveAddress(window.location.href)
    if (!page || !page.api) return giveUp()
    const visit = known || newVisit()
    return open(page, visit, {
      arrive: () => window.history.replaceState({ ...event.state, visit }, ''),
      giveUp,
      scroll: () => (scrolls.has(visit) ? window.scrollTo(...scrolls.get(visit)) : scrollToStart())
    })
  }

  // Leaving for good: coming back is a page load, where the browser puts the scroll back itself
  const onPageHide = () => { window.history.scrollRestoration = 'auto' }

  const start = () => {
    window.history.replaceState({ ...window.history.state, visit: shown.visit }, '')
    document.addEventListener('click', onClick)
    window.addEventListener('popstate', onPopState)
    window.addEventListener('pagehide', onPageHide)
    return () => {
      cancel()
      document.removeEventListener('click', onClick)
      window.removeEventListener('popstate', onPopState)
      window.removeEventListener('pagehide', onPageHide)
    }
  }

  return { start, navigate }
}
