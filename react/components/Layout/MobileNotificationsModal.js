import React, { useState, useEffect, useCallback, useRef } from 'react'
import { FaBell, FaTimes } from 'react-icons/fa'
import ParseLinks from '../ParseLinks'
import { usePolling } from '../../hooks/usePolling'
import Modal from '../Modal'
import { useLatestRequest } from '../../hooks/useLatestRequest'
import ErrorNote from '../ErrorNote'
import api from '../../utils/api'
import Loading from '../Loading'

/**
 * MobileNotificationsModal - Mobile drawer for notifications
 *
 * Displays user notifications in a slide-up drawer with:
 * - List of notifications with dismiss buttons
 * - Link to notification settings
 * - Polling for updates while open
 */
const MobileNotificationsModal = ({
  isOpen,
  onClose,
  initialNotifications = null,
  onNotificationsUpdate = null
}) => {
  const [notifications, setNotifications] = useState(initialNotifications?.notifications || [])
  const [showSettings, setShowSettings] = useState(initialNotifications?.showSettings || false)
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState(null)
  const [dismissError, setDismissError] = useState(null)
  const isLoading = useRef(false) // a ref, so two calls in a row see each other

  // Load notifications from API
  const begin = useLatestRequest()
  const loadNotifications = useCallback(async () => {
    if (isLoading.current) return

    isLoading.current = true
    setLoading(true)
    const isLatest = begin()
    try {
      const data = await api.poll('/api/notifications/')
      if (data.success === 0) throw new Error(data.error || 'Failed to load notifications')
      if (!isLatest()) return
      const notificationList = data.notifications || []
      setNotifications(notificationList)
      setShowSettings(data.showSettings || false)
      setError(null)

      // Notify parent of updated count
      if (onNotificationsUpdate) {
        onNotificationsUpdate(notificationList.length)
      }
    } catch (err) {
      console.error('Failed to load notifications:', err)
      setError(err.message)
    } finally {
      isLoading.current = false
      setLoading(false)
    }
  }, [onNotificationsUpdate, begin])

  // Dismiss a notification
  const handleDismiss = async (notifiedId) => {
    setDismissError(null)
    try {
      const data = await api.post('/api/notifications/dismiss', { notified_id: notifiedId })
      if (data.notifications) {
        begin() // a poll already on its way may still have the one just dismissed
        setNotifications(data.notifications)
        // Notify parent of updated count
        if (onNotificationsUpdate) {
          onNotificationsUpdate(data.notifications.length)
        }
      } else {
        setDismissError(data.error || 'The notification was not dismissed. Please try again.')
      }
    } catch (err) {
      console.error('Error dismissing notification:', err)
      setDismissError('The notification was not dismissed. Please try again.')
    }
  }

  // Load notifications when modal opens
  useEffect(() => {
    if (isOpen) {
      setError(null)
      setDismissError(null)
      loadNotifications()
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- only on opening, not when the parent renders
  }, [isOpen])

  // Every 2 minutes; after a failed load, not until Retry works
  usePolling(loadNotifications, 120000, { enabled: isOpen && !error })

  // Lock body scroll when modal is open
  useEffect(() => {
    if (isOpen) {
      document.body.style.overflow = 'hidden'
    } else {
      document.body.style.overflow = ''
    }
    return () => {
      document.body.style.overflow = ''
    }
  }, [isOpen])

  if (!isOpen) return null

  const hasNotifications = notifications.length > 0

  return (
    <Modal
      onClose={onClose}
      label="Notifications"
      overlayClassName="modal-overlay--bottom"
      className="mobile-modal-drawer"
    >
      {/* Header */}
      <div className="mobile-modal-header">
        <div className="mobile-notifications-header-title">
          <FaBell className="mobile-notifications-header-icon" />
          <span>Notifications</span>
          {hasNotifications && (
            <span className="mobile-modal-badge">{notifications.length}</span>
          )}
        </div>
        <button type="button" onClick={onClose} className="mobile-modal-close-btn" aria-label="Close notifications">
          <FaTimes />
        </button>
      </div>

      {/* Content area */}
      <div className="mobile-notifications-content">
        {error ? (
          <div className="mobile-modal-api-error">
            <strong>Error loading notifications:</strong> {error}
            <button
              type="button"
              onClick={() => {
                setError(null)
                loadNotifications()
              }}
              className="mobile-modal-retry-btn"
            >
              Retry
            </button>
          </div>
        ) : loading && notifications.length === 0 ? (
          <Loading as="div" what="notifications" className="mobile-modal-loading" />
        ) : (
          <>
            {showSettings && (
              <div className="mobile-notifications-settings-prompt">
                <strong>Configure notifications</strong>
                <p className="mobile-notifications-settings-text">
                  You haven't configured any notifications yet. Tap settings below to get started.
                </p>
              </div>
            )}

            <ErrorNote>{dismissError}</ErrorNote>

            {hasNotifications ? (
              <ul className="mobile-notifications-list">
                {notifications.map((notification, index) => (
                  <li key={notification.notified_id || index} className="mobile-notifications-list-item">
                    <button
                      type="button"
                      onClick={() => handleDismiss(notification.notified_id)}
                      className="mobile-notifications-dismiss-btn"
                      title="Dismiss notification"
                      aria-label="Dismiss notification"
                    >
                      <FaTimes />
                    </button>
                    <div className="mobile-notifications-text">
                      <ParseLinks text={notification.text} />
                    </div>
                  </li>
                ))}
              </ul>
            ) : (
              <div className="mobile-modal-empty">
                {showSettings ? 'Configure notifications to get started' : 'No new notifications'}
              </div>
            )}
          </>
        )}
      </div>

      {/* Footer */}
      <div className="mobile-modal-footer">
        <a href="/title/Settings#notifications" className="mobile-modal-footer-link">
          Notification settings
        </a>
      </div>
    </Modal>
  )
}

export default MobileNotificationsModal
