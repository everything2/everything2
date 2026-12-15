// Send a private message through POST /api/messages/create, the same way from every place a
// message can be sent (#4869).
//
// body: { for: 'name' } or { for_id: N }, plus { message, send_as? }.
//
// Resolves when the message was delivered, with the API's result and, if some members of a
// usergroup are ignoring the sender, a `warning` to show. Rejects with an Error whose message
// is the API's explanation (no such user, they're ignoring you, empty message, ...).
export const ignoredWarning = (count) => {
  if (!count) return undefined
  return count === 1
    ? 'Message sent, but 1 member is ignoring you'
    : `Message sent, but ${count} members are ignoring you`
}

export async function sendMessage(body) {
  const response = await fetch('/api/messages/create', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Accept': 'application/json'
    },
    credentials: 'same-origin',
    body: JSON.stringify(body)
  })

  let data = null
  try {
    data = await response.json()
  } catch (e) {
    data = null
  }

  if (!data || !data.success) {
    throw new Error((data && data.error) || 'The message could not be sent. Please try again.')
  }

  return { ...data, warning: ignoredWarning(data.ignored_by) }
}

export default sendMessage
