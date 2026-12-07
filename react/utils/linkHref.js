// A link a member typed in for others to follow (a podcast's audio, a client's home page),
// ready for an href: the link itself when it opens as a web address or a page on this site,
// otherwise null so the caller shows it as text or leaves it out. Parsed the way the browser
// will parse the href.
const LINK_PROTOCOLS = new Set(['http:', 'https:', 'irc:', 'ircs:', 'ftp:'])

export const linkHref = (url) => {
  if (typeof url !== 'string' || url.trim() === '') return null
  try {
    return LINK_PROTOCOLS.has(new URL(url, 'https://everything2.com/').protocol) ? url : null
  } catch (e) {
    return null
  }
}
