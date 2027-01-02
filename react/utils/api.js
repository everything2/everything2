import { reportClientError } from './reportClientError'

/**
 * Calls to our own API. The answer is the parsed body:
 *
 *   const data = await api.get('/api/node_search', { q: 'tea', limit: 5 })
 *   const data = await api.post(`/api/drafts/${id}`, { title })
 *   if (!data.success) setError(data.error)
 *
 * A refusal is an answer: whatever its HTTP status, its success is 0 and error usually says why
 * (status is there too, when it isn't 200).
 * No answer throws: the network failed, the server did (the error has its status), or what it sent
 * can't be read.
 * What's worth looking into is reported (see reportClientError).
 *
 * Parameters that are empty aren't sent. options go to fetch: signal, cache, keepalive, headers.
 */
const query = (params) => new URLSearchParams(
  Object.entries(params).filter(([, value]) => value !== '' && value !== null && value !== undefined && value !== false)
    .map(([name, value]) => [name, value === true ? '1' : String(value)])
).toString()

const send = async (method, path, body, { headers, ...options } = {}) => {
  const report = (type, message, more) => reportClientError(type, message, { request_url: path, request_method: method, ...more })
  const isForm = typeof FormData !== 'undefined' && body instanceof FormData
  const isJSON = body !== undefined && !isForm
  let response
  try {
    response = await fetch(path, {
      method,
      credentials: 'same-origin',
      ...options,
      headers: { Accept: 'application/json', ...(isJSON && { 'Content-Type': 'application/json' }), ...headers },
      ...(body !== undefined && { body: isJSON ? JSON.stringify(body) : body }),
    })
  } catch (err) {
    // A page that's being left, or a phone that lost its signal, ends the requests it had open.
    // It matters when it was something the reader asked to save.
    if (method !== 'GET' && err.name !== 'AbortError') report('network_error', err.message)
    throw err
  }

  let data = null
  let answered = true
  try {
    data = await response.json()
  } catch (err) {
    if (err.name === 'AbortError') throw err
    answered = false
  }
  const { status } = response
  const refused = response.ok === false
  const failed = status >= 500
  if (refused && !failed) answered = true // there needn't be a body: the status says it
  if (failed || !answered) {
    report('api_error', `HTTP ${status}: ${response.statusText || ''}`, { response_status: status })
  }
  if (!answered || (failed && !data?.error)) {
    throw Object.assign(new Error(refused ? `HTTP ${status}` : 'The answer could not be read'), { status })
  }
  return refused ? { ...data, success: 0, status } : data
}

const api = {
  get: (path, params, options) => {
    const asked = params ? query(params) : ''
    return send('GET', asked ? `${path}?${asked}` : path, undefined, options)
  },
  // A request the page makes by itself, on a timer: it doesn't count as the member being here,
  // and never gets the browser's copy of the last answer (#4061)
  poll: (path, params) => api.get(path, params, { cache: 'no-store', headers: { 'X-Ajax-Idle': '1' } }),
  post: (path, body, options) => send('POST', path, body, options),
  put: (path, body, options) => send('PUT', path, body, options),
  delete: (path, body, options) => send('DELETE', path, body, options),
}

export default api
