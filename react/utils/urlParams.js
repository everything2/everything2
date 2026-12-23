/**
 * The page's URL parameters: the one place that reads and changes them.
 *
 *   const params = urlParams()
 *   params.text('usersearch')                        // a string, '' when missing
 *   params.text(['old_e2node_id', 'repare'])         // the first of these names with a value
 *   params.number('page', 0, { min: 0 })             // a whole number
 *   params.flag('raw')                               // a checkbox: on unless missing, blank or 0
 *   params.oneOf('orderby', ['title', 'date'])       // one of the list, else its first entry
 *
 *   hrefWithParams({ page: 2, usersearch: null })    // this page's address with these changes
 *   pushParams({ page: 2 })                          // go there without reloading
 *   replaceParams({ edit: null })                    // tidy the address, no new history entry
 *   onUrlChange(fn)                                  // back/forward; returns the unsubscriber
 *
 * A missing parameter and a blank one both give the fallback. When a name is repeated, the
 * first one counts, as on the server.
 *
 * Components don't touch window.location or window.history for parameters themselves, so a
 * client-side router can take over here.
 */

// The server also splits on ';' (Plack does), which is what makes links holding a stray
// "&amp;page=2" work. A real ';' in a value is always sent as %3B.
const parse = (search) => new URLSearchParams((search || '').replace(/;/g, '&'))

const currentSearch = () => (typeof window !== 'undefined' ? window.location.search : '')

export const urlParams = (search = currentSearch()) => {
  const query = parse(search)
  const value = (names) => [].concat(names).map((name) => query.get(name)).find(Boolean) || ''

  return {
    text: (names, fallback = '') => value(names) || fallback,

    // Below min (or not a number) gives the fallback, above max gives max
    number: (names, fallback = 0, { min = -Infinity, max = Infinity } = {}) => {
      const number = parseInt(value(names), 10)
      if (Number.isNaN(number) || number < min) return fallback
      return Math.min(number, max)
    },

    flag: (names, fallback = false) => {
      const flag = value(names)
      return flag ? flag !== '0' : fallback
    },

    oneOf: (names, allowed, fallback = allowed[0]) => {
      const choice = value(names)
      return allowed.includes(choice) ? choice : fallback
    }
  }
}

// null, undefined, false and '' remove a parameter; true is sent as 1; the rest of the query
// (?node_id=, which may be what names the page) is kept.
export const hrefWithParams = (changes = {}) => {
  const query = parse(currentSearch())
  Object.entries(changes).forEach(([name, value]) => {
    if (value === null || value === undefined || value === false || value === '') query.delete(name)
    else query.set(name, value === true ? '1' : String(value))
  })
  const rest = query.toString()
  return window.location.pathname + (rest ? `?${rest}` : '')
}

export const pushParams = (changes) => {
  window.history.pushState({}, '', hrefWithParams(changes))
}

export const replaceParams = (changes, hash = window.location.hash || '') => {
  window.history.replaceState({}, '', hrefWithParams(changes) + hash)
}

export const onUrlChange = (fn) => {
  window.addEventListener('popstate', fn)
  return () => window.removeEventListener('popstate', fn)
}
