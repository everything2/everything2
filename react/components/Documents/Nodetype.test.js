import React from 'react'
import { render } from '@testing-library/react'
import Nodetype from './Nodetype'
import fixture from '../../__fixtures__/pagestate/nodetype.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Nodetype (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Nodetype data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Nodetype data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// #4762: each permission shows the group it names, its members, and whether it is inherited.
describe('Nodetype permissions', () => {
  const withPermissions = (perms) => ({
    ...fixture.contentData,
    nodetype: { ...fixture.contentData.nodetype, ...perms },
  })
  const section = (container, heading) =>
    [...container.querySelectorAll('.nodetype__header')].find((h) => h.textContent.includes(heading)).nextElementSibling

  it('lists the group and its members (the captured page)', () => {
    const { container } = render(<Nodetype data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    const readers = section(container, 'Authorized Readers')
    expect(readers.textContent).toContain('edev (usergroup)')
    expect(readers.querySelectorAll('.nodetype__members li').length).toBe(fixture.contentData.nodetype.readers.members.length)
    expect(readers.textContent).toContain('genericdev (user)')
    expect(section(container, 'Authorized Deleters').textContent).toContain('gods (usergroup)')
  })

  it('marks an inherited permission and shows the parent type\'s group', () => {
    const { container } = render(
      <Nodetype
        data={withPermissions({ readers: { inherited: 1, group: { node_id: 114, title: 'gods', type: 'usergroup' }, members: [] } })}
        e2={fixture}
        user={fixture.user || {}}
      />
    )
    const readers = section(container, 'Authorized Readers')
    expect(readers.textContent).toContain('gods (usergroup)')
    expect(readers.textContent).toContain('inherited from parent')
  })

  it('says who an empty permission allows: anyone to read or create, only admins to delete', () => {
    const { container } = render(
      <Nodetype
        data={withPermissions({
          readers: { inherited: 0, group: null, members: [] },
          writers: { inherited: 1, group: null, members: [] },
          deleters: { inherited: 0, group: null, members: [] },
        })}
        e2={fixture}
        user={fixture.user || {}}
      />
    )
    expect(section(container, 'Authorized Readers').textContent).toBe('anyone')
    expect(section(container, 'Authorized Creators').textContent).toBe('anyone (inherited from parent)')
    expect(section(container, 'Authorized Deleters').textContent).toBe('admins only')
  })
})
