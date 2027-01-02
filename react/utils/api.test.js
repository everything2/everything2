import api from './api'
import { reportClientError } from './reportClientError'

const answer = (body, { ok = true, status = 200, statusText = 'OK' } = {}) => ({
  ok, status, statusText, json: async () => { if (body === undefined) throw new SyntaxError('Unexpected token <'); return body }
})

beforeEach(() => {
  jest.clearAllMocks()
  global.fetch = jest.fn().mockResolvedValue(answer({ success: 1 }))
})

describe('what is sent', () => {
  it('get: the parameters that have a value, as the query', async () => {
    await api.get('/api/node_search', { q: 'tea & milk', limit: 5, archived: true, scope: '', page: null, from: undefined, hidden: false, startat: 0 })
    expect(global.fetch).toHaveBeenCalledWith('/api/node_search?q=tea+%26+milk&limit=5&archived=1&startat=0', {
      method: 'GET', credentials: 'same-origin', headers: { Accept: 'application/json' }
    })
  })

  it('get: just the address when there are none', async () => {
    await api.get('/api/poll', { page: '' })
    expect(global.fetch.mock.calls[0][0]).toBe('/api/poll')
  })

  it.each(['post', 'put', 'delete'])('%s: the body as JSON', async (method) => {
    await api[method]('/api/drafts/7', { title: 'tea' })
    expect(global.fetch).toHaveBeenCalledWith('/api/drafts/7', {
      method: method.toUpperCase(), credentials: 'same-origin', body: '{"title":"tea"}',
      headers: { Accept: 'application/json', 'Content-Type': 'application/json' }
    })
  })

  it('post: no body when there is none, and a form as it is', async () => {
    const form = new FormData()
    await api.post('/api/favorites/7/action/favorite')
    await api.post('/api/user/upload-image', form)
    const [bare, upload] = global.fetch.mock.calls.map(([, options]) => options)
    expect(bare).toEqual({ method: 'POST', credentials: 'same-origin', headers: { Accept: 'application/json' } })
    expect(upload.body).toBe(form)
    expect(upload.headers).toEqual({ Accept: 'application/json' }) // the browser adds the form's own
  })

  it('passes options on', async () => {
    const { signal } = new AbortController()
    await api.get('/api/chatter/', {}, { signal, headers: { 'X-Test': '1' } })
    const [, options] = global.fetch.mock.calls[0]
    expect(options.signal).toBe(signal)
    expect(options.headers).toEqual({ Accept: 'application/json', 'X-Test': '1' })
  })

  it('poll: marked as not the member, and never from the cache', async () => {
    await api.poll('/api/chatter/', { since: 5 })
    expect(global.fetch).toHaveBeenCalledWith('/api/chatter/?since=5', expect.objectContaining({
      cache: 'no-store', headers: { Accept: 'application/json', 'X-Ajax-Idle': '1' }
    }))
  })
})

describe('what comes back', () => {
  it('the body', async () => {
    global.fetch.mockResolvedValue(answer([{ title: 'tea' }]))
    expect(await api.get('/api/newwriteups')).toEqual([{ title: 'tea' }])
    expect(reportClientError).not.toHaveBeenCalled()
  })

  it.each([
    ['with a reason', { error: 'Not yours' }, { error: 'Not yours', success: 0, status: 403 }],
    ['that says it succeeded', { success: 1 }, { success: 0, status: 403 }],
    ['with no body', undefined, { success: 0, status: 403 }],
  ])('a refusal %s is an answer', async (_, body, result) => {
    global.fetch.mockResolvedValue(answer(body, { ok: false, status: 403, statusText: 'Forbidden' }))
    expect(await api.post('/api/drafts/7')).toEqual(result)
    expect(reportClientError).not.toHaveBeenCalled()
  })

  it('a server error that explains itself is an answer, and is reported', async () => {
    global.fetch.mockResolvedValue(answer({ error: 'Failed to create room' }, { ok: false, status: 500, statusText: 'Oops' }))
    expect(await api.post('/api/chatroom/create_room', {})).toMatchObject({ success: 0, error: 'Failed to create room' })
    expect(reportClientError).toHaveBeenCalledWith('api_error', 'HTTP 500: Oops', {
      request_url: '/api/chatroom/create_room', request_method: 'POST', response_status: 500
    })
  })

  it.each([
    ['a server error that does not', { ok: false, status: 502, statusText: 'Bad Gateway' }, 'HTTP 502'],
    ["a page that isn't JSON", {}, 'The answer could not be read'],
  ])('%s throws, and is reported', async (_, response, message) => {
    global.fetch.mockResolvedValue(answer(undefined, response))
    await expect(api.get('/api/poll')).rejects.toThrow(message)
    expect(reportClientError).toHaveBeenCalledTimes(1)
  })

  it.each([
    ['get', 'Failed to fetch', 'TypeError', 0],
    ['post', 'Failed to fetch', 'TypeError', 1],
    ['post', 'Aborted', 'AbortError', 0],
  ])('%s: a network failure (%s) throws', async (method, message, name, reports) => {
    global.fetch.mockRejectedValue(Object.assign(new Error(message), { name }))
    await expect(api[method]('/api/poll')).rejects.toThrow(message)
    expect(reportClientError).toHaveBeenCalledTimes(reports)
  })
})
