import React from 'react'

/**
 * Why something didn't work, next to the button that was pressed. Nothing when there's nothing to say.
 */
const ErrorNote = ({ children }) => (
  children ? <div className="modal-compact__status modal-compact__status--error" role="alert">{children}</div> : null
)

export default ErrorNote
