import React from 'react'
import { showPage } from '../../test-utils'
import BadSpellingsListing from './BadSpellingsListing'

const ANSWER = {
  success: 1, shown_count: 2, total_count: 5, user_has_disabled: false, setting_node_id: 33,
  spellings: [{ invalid: 'alot', correction: 'a lot' }, { invalid: 'should of', correction: 'should <em>have</em>' }],
}
const show = (user, answer) => showPage(<BadSpellingsListing user={user} />, '/api/bad_spellings_listing', { ...ANSWER, ...answer })

describe('BadSpellingsListing', () => {
  it('lists each misspelling with its correction', async () => {
    const { container } = await show({})
    const cells = [...container.querySelectorAll('td')].map((td) => td.textContent)
    expect(cells).toEqual(['alot', 'a lot', 'should of', 'should have'])
    expect(container.querySelector('td em')).toHaveTextContent('have')
  })
  it('tells editors the total, and administrators where the setting is', async () => {
    const staff = await show({ admin: true, editor: true })
    expect(staff.container.textContent).toContain('(2 entries shown, 5 total)')
    expect(staff.container.querySelector('a[href="/?node_id=33"]')).not.toBeNull()
  })
  it.each([[{ admin: false, editor: false }], [undefined]])('tells %j neither', async (user) => {
    const { container } = await show(user)
    expect(container.textContent).toContain('(2 entries)')
    expect(container.textContent).not.toContain('Site administrators')
  })
  it.each([
    [false, 'enabled, the recommended setting'],
    [true, 'disabled, which is not recommended'],
  ])('says how the viewer has it: off is %s', async (user_has_disabled, text) => {
    expect((await show({}, { user_has_disabled })).container.textContent).toContain(`You currently have it ${text}.`)
  })
  it("says why it can't", async () => {
    const { container } = await show({}, { success: 0, error: 'Error: unable to get spelling setting.' })
    expect(container.textContent).toBe('Error: unable to get spelling setting.')
  })
})
