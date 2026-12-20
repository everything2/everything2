/**
 * The lastnode_id cookie: where a member came from, for the softlink their next page makes.
 *
 * It's set the moment a member follows a link from an e2node (or a writeup, which counts as its
 * e2node) and cleared as soon as the next page loads, so it only ever describes one click. A
 * page reached any other way (a sidebar link, a typed URL, a reload) finds no cookie and makes
 * no softlink. The short lifetime is a backstop for a click that never leads anywhere.
 *
 * The server reads it in Everything::HTML::gotoNode, after a link's own ?lastnode_id.
 */
const NAME = 'lastnode_id'
const LIFETIME_SECONDS = 60

export function setLastNodeCookie(nodeId) {
  if (!(nodeId > 0)) return
  document.cookie = `${NAME}=${nodeId}; path=/; SameSite=Lax; max-age=${LIFETIME_SECONDS}`
}

export function clearLastNodeCookie() {
  document.cookie = `${NAME}=; path=/; SameSite=Lax; max-age=0`
}
