import React from 'react'
import { render, screen } from '@testing-library/react'
import '@testing-library/jest-dom'
import RoomTopic from './RoomTopic'

const show = (text) => render(<RoomTopic text={text} />).container

describe('RoomTopic', () => {
  it('shows what was typed, not the codes it was saved with', () => {
    expect(show('I &lt;3 noding').textContent).toBe('I <3 noding')
    expect(show('2 &gt; 1 &amp; caf&eacute;').textContent).toBe('2 > 1 & café')
    expect(show('R&D & fun').textContent).toBe('R&D & fun')
  })

  it('keeps links working', () => {
    show('Read [tea], or [go outside|step out]')
    expect(screen.getByText('tea')).toHaveAttribute('href', expect.stringContaining('/title/tea'))
    expect(screen.getByText('step out')).toHaveAttribute('href', expect.stringContaining('/title/go'))
  })

  it('leaves links as typed when asked', () => {
    const { container } = render(<RoomTopic text="set to '[tea] &lt;3'" links={false} />)
    expect(container.textContent).toBe("set to '[tea] <3'")
    expect(container.querySelector('a')).toBeNull()
  })

  it('shows the simple tags a topic may have', () => {
    const topic = show('<b>Quiet</b> please.<br>Thank you')
    expect(topic.querySelector('b')).toHaveTextContent('Quiet')
    expect(topic.querySelector('br')).toBeInTheDocument()
    expect(topic.textContent).toBe('Quiet please.Thank you')
  })

  it('leaves out anything else', () => {
    const topic = show('Hi <img src="x" onerror="alert(1)"><script>alert(1)</script><b onclick="alert(1)">there</b>')
    expect(topic.querySelector('img, script, [onclick]')).toBeNull()
    expect(topic.textContent).toBe('Hi there')
  })

  it('leaves out characters that turn the text after them around', () => {
    expect(show('Test&#8238; Topic').textContent).toBe('Test Topic')
    expect(show('Test&#x202E; <b>Topic</b>').textContent).toBe('Test Topic')
    expect(show('Test\u202e Topic&rlm;').textContent).toBe('Test Topic')
    expect(show('test &#12;test').textContent).toBe('test test')
    expect(show('&#9731; &#x1F332; &#38;').textContent).toBe('☃ 🌲 &')
    expect(show('שלום noders').textContent).toBe('שלום noders')
  })

  it('shows nothing without a topic', () => {
    expect(show(null)).toBeEmptyDOMElement()
    expect(show('')).toBeEmptyDOMElement()
  })
})
