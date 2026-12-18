import React from 'react'
import LinkNode from './LinkNode'

/**
 * The sender of a chatterbox message: a link to them, shown by their costume
 * during Halloween (the API sends `author.costume` only then). The link still
 * goes to the real user. #4673
 */
const ChatAuthor = ({ author }) => (
  <LinkNode type={author.type} title={author.title} display={author.costume || undefined} />
)

export default ChatAuthor
