import React from 'react'
import { render } from '@testing-library/react'
import Recording from './Recording'
import fixture from '../../__fixtures__/pagestate/recording.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
// LinkNode is a plain anchor helper (no react-router), so no router provider is needed.
describe('Recording (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Recording data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Recording data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('Recording links', () => {
  const data = (link) => ({ can_edit: false, recording: { node_id: 1, title: 'Episode', link } })
  it('links the audio file', () => {
    const { container } = render(<Recording data={data('https://example.com/ep.mp3')} />)
    expect(container.querySelector('.recording__download-link').getAttribute('href')).toBe('https://example.com/ep.mp3')
  })
  it('leaves out a link that is not a web address', () => {
    const { container } = render(<Recording data={data('javascript:void(0)')} />)
    expect(container.querySelector('.recording__download-link')).toBeNull()
  })
})
