import React, { useState } from 'react'

/**
 * A member's new email address waiting for confirmation (#4908). The link goes to the new
 * address; the account keeps its current one until it's followed. Shown under the email field
 * in Settings and on the profile editor, with a way to drop the change.
 */
const PendingEmailNotice = ({ email, onCancelled }) => {
  const [cancelling, setCancelling] = useState(false)
  const [error, setError] = useState(null)
  if (!email) return null

  const cancel = async () => {
    setCancelling(true)
    setError(null)
    try {
      const res = await fetch('/api/user/cancel_email_change', { method: 'POST', credentials: 'same-origin' })
      const result = await res.json()
      if (!result.success) throw new Error(result.error || 'Could not cancel the change')
      if (onCancelled) onCancelled()
    } catch (err) {
      setError(err.message)
    } finally {
      setCancelling(false)
    }
  }

  return (
    <div className="email-pending-notice" role="status">
      Waiting for confirmation: we sent a link to <strong>{email}</strong>. Your address
      changes when you follow it.{' '}
      <button type="button" className="email-pending-notice__cancel" onClick={cancel} disabled={cancelling}>
        {cancelling ? 'Cancelling…' : 'Cancel this change'}
      </button>
      {error && <div className="email-pending-notice__error">{error}</div>}
    </div>
  )
}

export default PendingEmailNotice
