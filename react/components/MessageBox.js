import React, { useState } from 'react'
import MessageModal from './MessageModal'
import { sendMessage } from '../utils/sendMessage'

/**
 * MessageBox - Inline message input that triggers MessageModal
 *
 * Used on user homenodes to send a quick message to that user.
 * Can show as a button or as an envelope icon (showAsIcon prop).
 */
const MessageBox = ({ recipientId, recipientTitle, showAsIcon = false }) => {
  const [isModalOpen, setIsModalOpen] = useState(false)

  const handleSend = async (recipient, message) => {
    const data = await sendMessage({ for_id: recipientId, message })
    return data.warning ? { success: true, warning: data.warning } : true
  }

  return (
    <>
      {showAsIcon ? (
        // showAsIcon is the homenode chip — keeps the envelope but adds a
        // "Message" label so users know what the button does (#4008,
        // discoverability fix).
        <button
          type="button"
          onClick={() => setIsModalOpen(true)}
          title={`Send message to ${recipientTitle}`}
          className="message-box__icon-btn user-display__icon-btn"
        >
          <span aria-hidden="true">✉</span>
          <span className="user-display__icon-label">Message</span>
        </button>
      ) : (
        <button
          type="button"
          onClick={() => setIsModalOpen(true)}
          className="message-box__text-btn"
        >
          Send Message
        </button>
      )}

      <MessageModal
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        replyTo={{
          author_user: {
            node_id: recipientId,
            title: recipientTitle,
            type: 'user'
          }
        }}
        onSend={handleSend}
      />
    </>
  )
}

export default MessageBox
