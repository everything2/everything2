import React from 'react'
import { render } from '@testing-library/react'
import Podcast from './Podcast'
import fixture from '../../__fixtures__/pagestate/podcast.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload.
describe('Podcast (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<Podcast data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<Podcast data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

describe('Podcast links', () => {
  const data = (link, recLink) => ({
    can_edit: false,
    podcast: { node_id: 1, title: 'Show', link, description: '', author: { node_id: 2, title: 'host' } },
    recordings: [{ node_id: 3, title: 'Episode', link: recLink }]
  })
  it('links the download and each recording', () => {
    const { container } = render(<Podcast data={data('https://example.com/show.mp3', '/audio/ep.mp3')} />)
    expect(container.querySelector('.podcast__download-link').getAttribute('href')).toBe('https://example.com/show.mp3')
    expect(container.querySelector('.podcast__recording-download').getAttribute('href')).toBe('/audio/ep.mp3')
  })
  it('leaves out a link that is not a web address', () => {
    const { container } = render(<Podcast data={data('javascript:void(0)', 'data:text/html,hi')} />)
    expect(container.querySelector('.podcast__download-link')).toBeNull()
    expect(container.querySelector('.podcast__recording-download')).toBeNull()
    expect(container.textContent).toContain('Episode')
  })
})
