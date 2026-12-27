// Every writeup on an e2node, including the ones the viewer's own settings
// (Pit of Abomination, reputation threshold) leave out of the page payload,
// which carries only e2node.hidden_count. Resolves to the writeup array;
// rejects with an Error on a failed request or a {success: 0} reply.
export async function fetchAllWriteups(e2nodeId) {
  const response = await fetch(`/api/e2node/${e2nodeId}/writeups`, { credentials: 'same-origin' })
  const data = await response.json()
  if (!response.ok || !data.success) {
    throw new Error(data.error || 'Could not load the writeups')
  }
  return data.group || []
}

// Writeups sorted as their ids are in the list; any that aren't in it go last, and without a list
// they stay as they are
export const inOrder = (writeups, ids) => {
  if (!ids) return writeups
  const place = new Map(ids.map((id, at) => [String(id), at]))
  const placeOf = (writeup) => place.get(String(writeup.node_id)) ?? ids.length
  return [...writeups].sort((a, b) => placeOf(a) - placeOf(b))
}
