import { sendMessage, ignoredWarning } from './sendMessage'

const reply = (body, ok = true) => Promise.resolve({ ok, json: () => Promise.resolve(body) })

describe('sendMessage (#4869)', () => {
  afterEach(() => { delete global.fetch })

  it('posts the message to the messages API', async () => {
    global.fetch = jest.fn(() => reply({ success: 1, successes: 1, ignored_by: 0 }))
    const data = await sendMessage({ for: 'root', message: 'hi' })
    expect(global.fetch).toHaveBeenCalledWith('/api/messages/create', expect.objectContaining({ method: 'POST' }))
    expect(JSON.parse(global.fetch.mock.calls[0][1].body)).toEqual({ for: 'root', message: 'hi' })
    expect(data.success).toBe(1)
    expect(data.warning).toBeUndefined()
  })

  it("shows the API's error, not an HTTP status", async () => {
    global.fetch = jest.fn(() => reply({ success: 0, error: 'There\'s no user or usergroup called "nobody".' }))
    await expect(sendMessage({ for: 'nobody', message: 'hi' })).rejects.toThrow('no user or usergroup called "nobody"')
  })

  it('says when the recipient is ignoring you', async () => {
    global.fetch = jest.fn(() => reply({ success: 0, error: 'root is ignoring you', ignores: 1 }))
    await expect(sendMessage({ for: 'root', message: 'hi' })).rejects.toThrow('root is ignoring you')
  })

  it('warns, but succeeds, when some group members are ignoring you', async () => {
    global.fetch = jest.fn(() => reply({ success: 1, successes: 3, ignored_by: 2, poll_messages: 1 }))
    const data = await sendMessage({ for: 'edev', message: 'hi' })
    expect(data.warning).toBe('Message sent, but 2 members are ignoring you')
    expect(data.poll_messages).toBe(1)
  })

  it('has a fallback when the reply is not JSON', async () => {
    global.fetch = jest.fn(() => Promise.resolve({ ok: false, json: () => Promise.reject(new Error('bad')) }))
    await expect(sendMessage({ for: 'root', message: 'hi' })).rejects.toThrow('The message could not be sent')
  })

  it('words the warning for one member or several', () => {
    expect(ignoredWarning(0)).toBeUndefined()
    expect(ignoredWarning(1)).toBe('Message sent, but 1 member is ignoring you')
    expect(ignoredWarning(4)).toBe('Message sent, but 4 members are ignoring you')
  })
})
