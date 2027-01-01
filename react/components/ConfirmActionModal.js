import React from 'react'
import Modal from './Modal'

/**
 * ConfirmActionModal - Reusable confirmation dialog for destructive actions
 *
 * Replaces the legacy confirmop JavaScript pattern with a React modal.
 * Used for actions that require user confirmation before proceeding.
 *
 * Props:
 *   isOpen - Boolean controlling modal visibility
 *   onClose - Function called when user cancels or closes modal
 *   onConfirm - Function called when user confirms the action
 *   title - Modal title (e.g., "Confirm Delete")
 *   message - Description of what will happen (e.g., "Do you really want to delete this?")
 *   confirmLabel - Label for confirm button (default: "OK")
 *   cancelLabel - Label for cancel button (default: "Cancel")
 *   confirmStyle - Style variant for confirm button: "danger" (red) or "default" (blue)
 *   error - Why it didn't work, if it didn't: shown above the buttons, with the modal still open
 *   isSubmitting - Boolean to show loading state on confirm button
 *   closeOnConfirm - If true, calls onClose() after onConfirm() returns. Use
 *     for synchronous confirmations (votes, removes); leave false for async
 *     operations that want to keep the modal open while showing isSubmitting.
 */
const ConfirmActionModal = ({
  isOpen,
  onClose,
  onConfirm,
  title = 'Confirm',
  message,
  confirmLabel = 'OK',
  cancelLabel = 'Cancel',
  confirmStyle = 'danger',
  error = null,
  isSubmitting = false,
  closeOnConfirm = false
}) => {
  const handleConfirm = (e) => {
    e.preventDefault()
    if (isSubmitting) return
    onConfirm()
    if (closeOnConfirm) onClose()
  }

  const confirmBtnClass = confirmStyle === 'danger'
    ? 'modal-compact__btn modal-compact__btn--danger modal-compact__btn--inline'
    : 'modal-compact__btn modal-compact__btn--inline'

  return (
    <Modal
      isOpen={isOpen}
      onClose={onClose}
      label={title}
      className="modal-compact modal-compact--centered"
      busy={isSubmitting}
    >
      <div className="modal-compact__content">
        <h3 className="modal-compact__title">{title}</h3>
        <p className="modal-compact__message">{message}</p>
        {error && <div className="modal-compact__status modal-compact__status--error" role="alert">{error}</div>}
        <div className="modal-compact__btn-row">
          <button
            type="button"
            onClick={onClose}
            className="modal-compact__btn modal-compact__btn--secondary modal-compact__btn--inline"
            disabled={isSubmitting}
          >
            {cancelLabel}
          </button>
          <button
            type="button"
            onClick={handleConfirm}
            className={confirmBtnClass}
            disabled={isSubmitting}
          >
            {isSubmitting ? 'Processing...' : confirmLabel}
          </button>
        </div>
      </div>
    </Modal>
  )
}

export default ConfirmActionModal
