/**
 * What the publish forms start with, worked out from the e2node's title.
 */

/**
 * Every writeup type (publishDefaults.test.js checks this against the fixtures)
 */
export const WRITEUPTYPES = [
  'definition', 'dream', 'essay', 'event', 'fiction', 'help', 'how-to', 'idea', 'lede', 'log',
  'opinion', 'person', 'personal', 'place', 'poetry', 'recipe', 'review', 'thing'
]

/**
 * Split a draft title into its e2node title and writeup type. A writeup that went back to drafts
 * is titled "e2node title (writeuptype)", and the second draft of a title "title (1)"; any other
 * comes back whole, brackets and all ("Mercury (planet)").
 */
export const parseDraftTitle = (title) => {
  if (!title) return { e2nodeTitle: '' }

  const match = title.match(/^(.+?)\s+\(([^)]+)\)$/)
  if (match && (WRITEUPTYPES.includes(match[2].toLowerCase()) || /^\d{1,2}$/.test(match[2]))) {
    return {
      e2nodeTitle: match[1],
      writeuptypeName: match[2]
    }
  }

  return { e2nodeTitle: title }
}

const DAYLOG = /^(January|February|March|April|May|June|July|August|September|October|November|December) [1-9]\d?, \d+/i
const OTHER_LOG = /^(dream|editor|root) Log: /i

/**
 * Daylogs ("December 22, 2026") and dream, editor and root logs: published as type "log" and kept
 * out of New Writeups unless the author says otherwise.
 */
export const isLogTitle = (title) => {
  const text = (title || '').trim()
  return DAYLOG.test(text) || OTHER_LOG.test(text)
}

/**
 * The writeup type to start with, as a node_id from writeuptypes: the one in the draft's title if
 * it was a writeup before, "log" for a log, otherwise "thing". (A second draft of the same title
 * is called "title (1)", which isn't a type.)
 */
export const suggestWriteuptype = (writeuptypes, { writeuptypeName, isLog }) => {
  const named = (name) => writeuptypes.find((wt) => wt.title.toLowerCase() === name.toLowerCase())
  const match = (writeuptypeName && named(writeuptypeName)) || (isLog && named('log')) || named('thing')
  return match ? match.node_id : null
}
