import React from 'react'
import { showPage } from '../../test-utils'
import EverythingIChing from './EverythingIChing'

const show = (answer) => showPage(<EverythingIChing />, '/api/everything_i_ching', { success: 1, ...answer })

describe('EverythingIChing', () => {
  it('draws both hexagrams from the bottom up, over their texts', async () => {
    const { container } = await show({
      primary: { node_id: 5, title: 'Lin, approach', pattern: 'BBBBFF', text: '<p>Before the first [change]</p><script>bad()</script>' },
      secondary: { node_id: 6, title: 'Fu, return, the turning point', pattern: 'BBBBBF', text: 'after' },
    })
    const drawn = [...container.querySelectorAll('.e2-iching__hex-table')].map((t) => [...t.querySelectorAll('img')].map((i) => i.alt[0]).join(''))
    expect(drawn).toEqual(['FFBBBB', 'FBBBBB'])
    expect([...container.querySelectorAll('.e2-iching__text-td')].map((td) => td.textContent)).toEqual(['Before the first change', 'after'])
    expect(container.querySelector('script')).toBeNull()
    expect(container.querySelector('.e2-iching__text-td a')).toHaveTextContent('change')
  })
  it("says why it can't", async () => {
    const { container } = await show({ success: 0, error: 'Not available' })
    expect(container.textContent).toBe('Not available')
  })
})
