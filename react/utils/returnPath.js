/**
 * Where a visitor goes after signing in (#4895).
 *
 * A guest who opens a page that needs a signed-in member is sent to the login page with that
 * page's address in ?return=. After signing in, they land back on it.
 *
 * The return path is only ever a path on this site. The rules match the server's
 * (ecore/Everything/ReturnPath.pm) -- keep the two in step: it must start with a single "/", with
 * no "//" or "/\" prefix, no backslashes and no control characters, and every percent-decoded
 * layer must keep the same prefix and have no control characters. On top of that, the browser's
 * own URL parser must agree it stays on this site. Anything else gives null, and the caller falls
 * back to the default page.
 */

export const LOGIN_PATH = '/node/superdoc/login'
const MAX_LENGTH = 2048

// eslint-disable-next-line no-control-regex
const CONTROL = /[\u0000-\u001f\u007f]/

const isLocal = (path, raw) => {
  if (!path.startsWith('/')) return false
  if (/^\/[/\\]/.test(path)) return false
  if (CONTROL.test(path)) return false
  if (raw && path.includes('\\')) return false
  return true
}

export const safeReturnPath = (path) => {
  if (typeof path !== 'string' || path.length === 0 || path.length > MAX_LENGTH) return null
  if (!isLocal(path, true)) return null

  let layer = path
  for (let i = 0; i < 3; i++) {
    let decoded
    try {
      decoded = decodeURIComponent(layer)
    } catch (e) {
      return null
    }
    if (decoded === layer) break
    if (!isLocal(decoded, false)) return null
    layer = decoded
  }

  // Let the browser's URL parser have the last word: resolved against this site, the path must
  // still be on this site.
  const here = typeof window !== 'undefined' && window.location && window.location.origin
  const base = here && here !== 'null' ? here : 'http://e2.invalid'
  try {
    const url = new URL(path, base)
    if (url.origin !== new URL(base).origin) return null
    // Never land on an action URL (e.g. ?op=logout) after signing in.
    url.searchParams.delete('op')
    return url.pathname + url.search + url.hash
  } catch (e) {
    return null
  }
}

// The validated ?return= on the current page, or null.
export const returnPathFromLocation = (search) => {
  const query = search ?? (typeof window !== 'undefined' ? window.location.search : '')
  return safeReturnPath(new URLSearchParams(query).get('return'))
}

// The login page, set to bring the visitor back to returnPath (default: where they are now).
export const loginHref = (returnPath) => {
  const here = typeof window !== 'undefined' ? window.location.pathname + window.location.search : null
  const target = safeReturnPath(returnPath ?? here)
  return target ? `${LOGIN_PATH}?return=${encodeURIComponent(target)}` : LOGIN_PATH
}
