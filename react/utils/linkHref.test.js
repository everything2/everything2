import { linkHref } from './linkHref'

describe('linkHref', () => {
  it('passes web, chat and site-relative links through unchanged', () => {
    for (const url of ['https://example.com/a.mp3', 'HTTP://Example.com', 'irc://irc.example.net/e2',
      'ftp://example.com/f.zip', '/audio/show.mp3', 'none', '//example.com/x']) {
      expect(linkHref(url)).toBe(url)
    }
  })
  it('has no href for an empty or missing link', () => {
    for (const url of ['', '   ', null, undefined, 42, {}]) {
      expect(linkHref(url)).toBeNull()
    }
  })
  it('has no href for a link that is not a web address', () => {
    for (const url of ['javascript:void(0)', 'JavaScript:void(0)', ' javascript:void(0)', 'java\tscript:void(0)',
      '\x01javascript:void(0)', 'data:text/html,hi', 'vbscript:x', 'mailto:x@example.com']) {
      expect(linkHref(url)).toBeNull()
    }
  })
})
