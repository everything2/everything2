/**
 * Text utility functions for E2
 */

// Named entities: Latin-1 in code point order from 160, then the others people use
const LATIN1 = ('nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr ' +
  'deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest ' +
  'Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ' +
  'ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig ' +
  'agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml ' +
  'eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml').split(' ')

const NAMED_ENTITIES = new Map([
  ...LATIN1.map((name, i) => [name, String.fromCharCode(160 + i)]),
  ['amp', '&'], ['lt', '<'], ['gt', '>'], ['quot', '"'], ['apos', "'"],
  ['AMP', '&'], ['LT', '<'], ['GT', '>'], ['QUOT', '"'], ['COPY', '\u00a9'], ['REG', '\u00ae'],
  ['OElig', '\u0152'], ['oelig', '\u0153'], ['Scaron', '\u0160'], ['scaron', '\u0161'], ['Yuml', '\u0178'],
  ['fnof', '\u0192'], ['circ', '\u02c6'], ['tilde', '\u02dc'], ['ensp', '\u2002'], ['emsp', '\u2003'],
  ['thinsp', '\u2009'], ['ndash', '\u2013'], ['mdash', '\u2014'], ['lsquo', '\u2018'], ['rsquo', '\u2019'],
  ['sbquo', '\u201a'], ['ldquo', '\u201c'], ['rdquo', '\u201d'], ['bdquo', '\u201e'], ['dagger', '\u2020'],
  ['Dagger', '\u2021'], ['bull', '\u2022'], ['hellip', '\u2026'], ['permil', '\u2030'], ['prime', '\u2032'],
  ['Prime', '\u2033'], ['lsaquo', '\u2039'], ['rsaquo', '\u203a'], ['euro', '\u20ac'], ['trade', '\u2122'],
  ['larr', '\u2190'], ['uarr', '\u2191'], ['rarr', '\u2192'], ['darr', '\u2193'], ['harr', '\u2194'],
  ['minus', '\u2212'], ['radic', '\u221a'], ['infin', '\u221e'], ['asymp', '\u2248'], ['ne', '\u2260'],
  ['le', '\u2264'], ['ge', '\u2265'], ['spades', '\u2660'], ['clubs', '\u2663'], ['hearts', '\u2665'], ['diams', '\u2666'],
  ...['Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi Rho - Sigma Tau Upsilon Phi Chi Psi Omega',
    'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigmaf sigma tau upsilon phi chi psi omega']
    .flatMap((names, row) => names.split(' ').map((name, i) => [name, String.fromCharCode(0x391 + row * 32 + i)]))
])

/**
 * Decode HTML entities in a string, named (&amp;, &eacute;) and numeric (&#123;, &#x7B;).
 *
 * One pass, so nothing is decoded twice: &amp;lt; is the text &lt;, not <. An entity it doesn't
 * know is left as it is. Works without a DOM.
 *
 * linkParser has a narrower one of its own on purpose: there, &#91; and &#93; are how a writer
 * escapes brackets, and must not turn into link syntax.
 *
 * @param {string} str - String potentially containing HTML entities
 * @returns {string} - String with entities decoded to their character equivalents
 */
export const decodeHtmlEntities = (str) => {
  if (!str || typeof str !== 'string') return str

  return str.replace(/&(?:#(\d+)|#[xX]([0-9a-fA-F]+)|([a-zA-Z][a-zA-Z0-9]*));/g, (match, dec, hex, name) => {
    if (name) return NAMED_ENTITIES.get(name) ?? match
    const code = dec ? parseInt(dec, 10) : parseInt(hex, 16)
    return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : match
  })
}
