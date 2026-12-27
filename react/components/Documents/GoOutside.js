import React, { useEffect, useState } from 'react'

/**
 * GoOutside - Moves user to the "outside" room (room 0) when it's opened, and says how that went.
 * Styles in CSS: .go-outside__*
 */
const GoOutside = () => {
  const [result, setResult] = useState(null)

  useEffect(() => {
    fetch('/api/chatroom/go_outside', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: '{}'
    })
      .then((response) => response.json())
      .catch(() => ({ success: 0, error: 'Could not load this page. Please try again.' }))
      .then((answer) => {
        setResult(answer)
        // Tell the sidebar
        if (answer.otherUsersData) {
          window.dispatchEvent(new CustomEvent('e2:otherUsersUpdate', { detail: answer }))
        }
      })
  }, [])

  if (!result) return <div className="go-outside"><p>Loading...</p></div>

  return (
    <div className="go-outside">
      {!result.success ? (
        <div className="go-outside__error-box">
          <p className="go-outside__warning-text">
            <strong>{result.error}</strong>
          </p>
          {!!result.locked_in && (
            <p>You can still send private messages, however, or talk to people in your current room.</p>
          )}
        </div>
      ) : (
        <div className="go-outside__success-box">
          <p>You step outside. You see many noders here.</p>
        </div>
      )}
    </div>
  )
}

export default GoOutside
