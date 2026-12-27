import React, { useEffect, useRef } from 'react'
import ReactModal from 'react-modal'

/**
 * Modal - The base of every dialog on the site
 *
 * react-modal does the work: it takes the focus and gives it back, keeps Tab inside, and hides the
 * page behind from screen readers. This adds the site's one overlay and says when a click on the
 * backdrop or Escape may close the dialog.
 *
 * Props:
 *   isOpen - Whether to show it. Leave out when the caller only renders it while open.
 *   onClose - Called for Escape and backdrop clicks; the dialog's own buttons call it themselves
 *   label - The dialog's name for screen readers: the same words as its visible title
 *   className - Class of the box itself
 *   overlayClassName - Extra class for the overlay, one of .modal-overlay's modifiers
 *   closeOnBackdrop, closeOnEscape - Pass false when closing would lose what was typed
 *   busy - A request is out: neither closes it until the answer is in
 */
const Modal = ({
  isOpen = true,
  onClose,
  label,
  className,
  overlayClassName = '',
  closeOnBackdrop = true,
  closeOnEscape = true,
  busy = false,
  children
}) => {
  const box = useRef(null)

  // A button that's disabled while its request is out, or a field that's gone, takes the focus with
  // it, and then Escape and Tab would no longer reach the dialog
  useEffect(() => {
    if (!box.current) return
    const focused = document.activeElement
    const lost = !focused || focused === document.body || (box.current.contains(focused) && focused.matches(':disabled'))
    if (lost) box.current.focus({ preventScroll: true })
  })

  // Nothing in the page while closed, so the dialog opened last is always the one on top
  if (!isOpen) return null

  return (
    <ReactModal
      isOpen
      contentRef={(node) => { box.current = node }}
      onRequestClose={onClose}
      contentLabel={label}
      className={className}
      overlayClassName={`modal-overlay ${overlayClassName}`.trim()}
      shouldCloseOnOverlayClick={closeOnBackdrop && !busy}
      shouldCloseOnEsc={closeOnEscape && !busy}
    >
      {children}
    </ReactModal>
  )
}

export default Modal
