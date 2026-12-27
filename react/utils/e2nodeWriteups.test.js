import { inOrder } from './e2nodeWriteups'

const writeups = [1, 2, 3].map((node_id) => ({ node_id }))
const ids = (list) => list.map((writeup) => writeup.node_id)

describe('inOrder', () => {
  it('sorts writeups as listed, whether ids are numbers or strings', () => {
    expect(ids(inOrder(writeups, ['3', 1, '2']))).toEqual([3, 1, 2])
  })

  it('puts the ones not listed last, as they were', () => {
    expect(ids(inOrder(writeups, [3]))).toEqual([3, 1, 2])
  })

  it('leaves them alone without a list', () => {
    expect(inOrder(writeups, undefined)).toBe(writeups)
  })
})
