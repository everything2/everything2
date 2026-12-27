import React from 'react'
import { renderE2Content } from './Editor/E2HtmlSanitizer'

/**
 * NoteletText - what a member wrote in their notelet, for the nodelet and the editor's preview:
 * simple HTML and [links], as in a writeup.
 */
const NoteletText = ({ text }) => (
  <div dangerouslySetInnerHTML={{ __html: renderE2Content(text || '').html }} />
)

export default NoteletText
