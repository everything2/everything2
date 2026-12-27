import React from 'react'
import { renderE2Content } from './Editor/E2HtmlSanitizer'

// Characters that can't be seen but change what's around them: control characters, and the ones that
// turn text around, which would run on past the topic
const UNSEEN = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/g
const CODE = /&(?:#x([0-9a-f]+)|#(\d+)|lrm|rlm);?/gi

// Takes them out, also where they're written as a code (&#8238;)
const withoutUnseen = (text) => text
  .replace(CODE, (code, hex, decimal) => {
    if (!hex && !decimal) return ''
    const point = parseInt(hex || decimal, hex ? 16 : 10)
    return point <= 0xffff && String.fromCharCode(point).replace(UNSEEN, '') === '' ? '' : code
  })
  .replace(UNSEEN, '')

/**
 * RoomTopic - a chat room's topic, or a log line that quotes one.
 *
 * Topics are saved as HTML (Application::htmlScreen: "<" is "&lt;", simple tags are kept), so they're
 * shown as HTML, through the same cleaner as writeups. [links] work as they do there, or stay as typed
 * with links={false}.
 */
const RoomTopic = ({ text, links = true }) => {
  if (!text) return null
  const { html } = renderE2Content(withoutUnseen(String(text)), { applyBreakTags: false, parseLinks: links })
  return <span dangerouslySetInnerHTML={{ __html: html }} />
}

export default RoomTopic
