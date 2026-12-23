import React, { useState, useEffect } from 'react'
import { urlParams } from '../../utils/urlParams'

/**
 * E2 Rot13 Encoder/Decoder
 *
 * A simple ROT13 cipher tool that rotates letters by 13 positions.
 * ROT13 is its own inverse (encoding and decoding are the same operation).
 */
const E2Rot13Encoder = () => {
  const [text, setText] = useState('')

  // Coming from a writeup (?lastnode_id=), start with its text. Any other node starts empty.
  useEffect(() => {
    const id = urlParams().number('lastnode_id', 0, { min: 1 })
    if (!id) return
    fetch(`/api/writeups/${id}`, { credentials: 'same-origin' })
      .then((response) => (response.ok ? response.json() : null))
      .then((writeup) => { if (writeup?.doctext) setText((typed) => typed || writeup.doctext) })
      .catch(() => {})
  }, [])

  // ROT13 transformation function
  const rot13 = (str) => {
    const am = 'abcdefghijklmABCDEFGHIJKLM'
    const nz = 'nopqrstuvwxyzNOPQRSTUVWXYZ'
    let result = ''

    for (let i = 0; i < str.length; i++) {
      const ch = str.charAt(i)
      const ca = am.indexOf(ch)

      if (ca >= 0) {
        result += nz.charAt(ca)
      } else {
        const cz = nz.indexOf(ch)
        if (cz >= 0) {
          result += am.charAt(cz)
        } else {
          result += ch
        }
      }
    }

    return result
  }

  const handleEncode = () => {
    setText(rot13(text))
  }

  return (
    <div className="rot13-encoder">
      <p className="rot13-encoder__intro">
        Paste text below and click the button to encode or decode using ROT13.
      </p>

      <form onSubmit={(e) => e.preventDefault()}>
        <textarea
          name="rotter"
          rows="15"
          value={text}
          onChange={(e) => setText(e.target.value)}
          className="rot13-encoder__textarea"
        />
        <br />
        <button
          type="button"
          onClick={handleEncode}
          className="rot13-encoder__button"
        >
          ROT13 Encode/Decode
        </button>
      </form>
    </div>
  )
}

export default E2Rot13Encoder
