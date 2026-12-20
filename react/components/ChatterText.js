import React from 'react'
import ChatAuthor from './ChatAuthor'
import ParseLinks from './ParseLinks'

/**
 * How a line of public chatter reads in the room: /me, /me's, /sing, /whisper, /death, /rolls,
 * /fireball (and its fire verbs), /sanctify, or plain "<author> text". Shared by the Chatterbox
 * nodelet and the phone's Chat drawer, so both show the room the same way.
 */
const parseMessageText = (msg) => {
  const text = msg.msgtext
  const author = msg.author_user

  // /me action → <em>username action</em>
  if (text.match(/^\/me(\b)(.*)/i)) {
    const match = text.match(/^\/me(\b)(.*)/i)
    return (
      <em>
        <ChatAuthor author={author} />
        {match[1]}
        <ParseLinks text={match[2]} />
      </em>
    )
  }

  // /me's action → <em>username's action</em>
  if (text.match(/^\/me's\s(.*)/i)) {
    const match = text.match(/^\/me's\s(.*)/i)
    return (
      <em>
        <ChatAuthor author={author} />'s <ParseLinks text={match[1]} />
      </em>
    )
  }

  // /sing or /sings → <username> ♪ song ♫
  if (text.match(/^\/sings?\b\s?(.*)/i)) {
    const match = text.match(/^\/sings?\b\s?(.*)/i)
    return (
      <>
        {'<'}
        <ChatAuthor author={author} />
        {'> '}
        <em>♪ <ParseLinks text={match[1]} /> ♫</em>
      </>
    )
  }

  // /whisper → <small><username> whisper</small>
  if (text.match(/(^\/whisper)(.*)/i)) {
    const match = text.match(/(^\/whisper)(.*)/i)
    return (
      <small>
        {'<'}
        <ChatAuthor author={author} />
        {'> '}
        <ParseLinks text={match[2]} />
      </small>
    )
  }

  // /death → <username> small-caps
  if (text.match(/(^\/death)(.*)/i)) {
    const match = text.match(/(^\/death)(.*)/i)
    return (
      <>
        {'<'}
        <ChatAuthor author={author} />
        {'> '}
        <span className="chatter-small-caps">
          <ParseLinks text={match[2]} />
        </span>
      </>
    )
  }

  // /rolls → small-caps formatting
  if (text.match(/^\/rolls(.*)/i)) {
    const match = text.match(/^\/rolls(.*)/i)
    let rollText = match[1]

    // Special case: coin flip (check for HTML entity or actual arrow)
    if (text.match(/^\/rolls 1d2 (&rarr;|→) 1/i)) {
      rollText = ' flips a coin → heads'
    } else if (text.match(/^\/rolls 1d2 (&rarr;|→) 2/i)) {
      rollText = ' flips a coin → tails'
    } else {
      // Replace HTML entity with actual arrow character for dice rolls
      rollText = ' rolls' + rollText.replace(/&rarr;/g, '→')
    }

    return (
      <span className="chatter-small-caps">
        <ChatAuthor author={author} />
        <ParseLinks text={rollText} />
      </span>
    )
  }

  // /fireball, /conflagrate, /immolate, /singe, /explode, /limn
  if (text.match(/^\/(fireball|conflagrate|immolate|singe|explode|limn)s?\s(.*)/i)) {
    const match = text.match(/^\/(fireball|conflagrate|immolate|singe|explode|limn)s?\s(.*)/i)
    const command = match[1].toLowerCase()
    const target = match[2]

    const fireballs = {
      fireball: 'BURSTS INTO FLAMES!!!',
      conflagrate: 'CONFLAGRATES!!!',
      immolate: 'IMMOLATES!!!',
      singe: 'is slightly singed. *cough*',
      explode: 'EXPLODES INTO PYROTECHNICS!!!',
      limn: 'IS LIMNED IN FLAMES!!!'
    }

    return (
      <>
        <span className="chatter-small-caps">
          <ChatAuthor author={author} />
          {' fireballs '}
          {target}
        </span>
        ...<br />
        <em>
          <ParseLinks text={`[${target}]`} />
          {' '}
          {fireballs[command]}
        </em>
      </>
    )
  }

  // /sanctify
  if (text.match(/^\/sanctify?\s(.*)/i)) {
    const match = text.match(/^\/sanctify?\s(.*)/i)
    const target = match[1]
    return (
      <>
        <span className="chatter-small-caps">
          <ChatAuthor author={author} />
          {' raises the hand of benediction...'}
        </span>
        <br />
        <em>
          <ParseLinks text={`[${target}]`} />
          {' has been SANCTIFIED!'}
        </em>
      </>
    )
  }

  // Default: <username> message
  return (
    <>
      {'<'}
      <ChatAuthor author={author} />
      {'> '}
      <ParseLinks text={text} />
    </>
  )
}

export default parseMessageText
