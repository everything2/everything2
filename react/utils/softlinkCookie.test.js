import { setLastNodeCookie, clearLastNodeCookie } from './softlinkCookie'

describe('softlinkCookie', () => {
  let written
  beforeEach(() => {
    written = []
    Object.defineProperty(document, 'cookie', {
      get: () => written[written.length - 1] || '',
      set: (value) => { written.push(value) },
      configurable: true,
    })
  })

  it('remembers the e2node for a minute', () => {
    setLastNodeCookie(123)
    expect(written).toEqual(['lastnode_id=123; path=/; SameSite=Lax; max-age=60'])
  })

  it('remembers nothing without an e2node', () => {
    setLastNodeCookie(0)
    setLastNodeCookie(undefined)
    expect(written).toEqual([])
  })

  it('clears it', () => {
    clearLastNodeCookie()
    expect(written).toEqual(['lastnode_id=; path=/; SameSite=Lax; max-age=0'])
  })
})
