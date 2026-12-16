import { safeReturnPath, returnPathFromLocation, loginHref, LOGIN_PATH } from './returnPath'

// The same cases as t/287_signin_return_path.t: the browser-side check must agree with the server's.
describe('safeReturnPath (#4895)', () => {
  it.each([
    ['/', '/'],
    ['/title/Message%20Inbox', '/title/Message%20Inbox'],
    ['/node/superdoc/Noding%20speedometer?speedyuser=root&clocknodes=50', '/node/superdoc/Noding%20speedometer?speedyuser=root&clocknodes=50'],
    ['/node/123#replies', '/node/123#replies'],
    ['/user/caf%C3%A9', '/user/caf%C3%A9'],
    ['/title/C%3A%5Cpath', '/title/C%3A%5Cpath']
  ])('accepts %s', (input, expected) => {
    expect(safeReturnPath(input)).toBe(expected)
  })

  it.each([
    undefined, null, '', 'title/Message', 'http://example.com/', 'https://example.com/x', 'javascript:alert(1)',
    '//example.com', '///example.com', '/\\example.com', '\\\\example.com', '/a\\b',
    '/%2F/example.com', '/%2f%2fexample.com', '/%5Cexample.com', '/%252F%252Fexample.com',
    '/\t/example.com', '/\n/example.com', '/\u0000', '/%09/example.com', '/%0d%0aSet-Cookie:x=1',
    ' /title/x', '/' + 'x'.repeat(3000), '/%E0%A4%A'
  ])('rejects %p', (input) => {
    expect(safeReturnPath(input)).toBeNull()
  })

  it('drops an op= action so signing in never lands on one', () => {
    expect(safeReturnPath('/title/Foo?op=logout&x=1')).toBe('/title/Foo?x=1')
  })
})

describe('returnPathFromLocation', () => {
  it('reads and checks ?return=', () => {
    expect(returnPathFromLocation('?return=%2Ftitle%2FDrafts')).toBe('/title/Drafts')
    expect(returnPathFromLocation('?return=%2F%2Fexample.com')).toBeNull()
    expect(returnPathFromLocation('')).toBeNull()
  })
})

describe('loginHref', () => {
  it('points at the login page with the return path', () => {
    expect(loginHref('/title/Message%20Inbox')).toBe(`${LOGIN_PATH}?return=%2Ftitle%2FMessage%2520Inbox`)
  })
  it('leaves an unsafe path off', () => {
    expect(loginHref('//example.com')).toBe(LOGIN_PATH)
  })
})
