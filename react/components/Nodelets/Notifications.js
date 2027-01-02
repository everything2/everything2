import React, { useEffect, useMemo, useRef, useState, useCallback } from 'react'
import NodeletContainer from '../NodeletContainer'
import ParseLinks from '../ParseLinks'
import { usePolling } from '../../hooks/usePolling'
import { useLatestRequest } from '../../hooks/useLatestRequest'
import ErrorNote from '../ErrorNote'
import api from '../../utils/api'

const Notifications = (props) => {
  const { notificationsData: initialData } = props
  const listRef = useRef(null)

  // Track current notifications (can be updated after dismiss)
  const [notificationsData, setNotificationsData] = useState(initialData)
  const [loading, setLoading] = useState(false)
  const [dismissError, setDismissError] = useState(null)

  // Update local state when props change (only if new data exists)
  // DO NOT update if initialData is undefined/null (happens on periodic refresh)
  useEffect(() => {
    if (initialData && initialData.notifications) {
      setNotificationsData(initialData)
    }
  }, [initialData])

  // Load notifications from API
  const begin = useLatestRequest()
  const loadNotifications = useCallback(async () => {
    if (loading) return

    setLoading(true)
    const isLatest = begin()
    try {
      const data = await api.poll('/api/notifications/')
      if (data.success !== 0 && isLatest()) setNotificationsData(data)
    } catch (error) {
      console.error('Error loading notifications:', error)
    } finally {
      setLoading(false)
    }
  }, [loading, begin])

  usePolling(loadNotifications, 120000, { isOpen: props.nodeletIsOpen })

  const { notifications, showSettings } = notificationsData || {}

  // Ensure notifications is always an array and never display empty array as "0"
  const notificationList = useMemo(() => (Array.isArray(notifications) ? notifications : []), [notifications])
  const hasNotifications = notificationList.length > 0
  // Convert showSettings to proper boolean to prevent rendering "0"
  const shouldShowSettings = Boolean(showSettings)

  // Settings link generated purely in React (no server-rendered HTML).
  // The unified Settings page reads the tab from the URL hash; '#notifications'
  // is the valid tab id. The old '/node/superdoc/Nodelet+Settings#notificationsnodeletsettings'
  // used an invalid hash that fell through to the default (nodelets) tab, and the
  // wrong base page. Match the mobile sibling (MobileNotificationsModal.js).
  const settingsUrl = '/title/Settings#notifications'

  // Handle dismiss button clicks
  useEffect(() => {
    const list = listRef.current
    if (!list) return

    const handleDismiss = async (event) => {
      const target = event.target
      if (!target.classList.contains('dismiss')) return

      event.preventDefault()

      // Extract notified_id from the dismiss button's class (format: "dismiss notified_123")
      const classMatch = target.className.match(/notified_(\d+)/)
      if (!classMatch) return

      const notifiedId = parseInt(classMatch[1], 10)
      setDismissError(null)

      try {
        const data = await api.post('/api/notifications/dismiss', { notified_id: notifiedId })
        // Update notifications with server response (contains updated HTML-rendered notifications)
        if (data.notifications) {
          begin() // a poll already on its way may still have the one just dismissed
          setNotificationsData(prev => ({
            ...prev,
            notifications: data.notifications
          }))
        } else {
          setDismissError(data.error || 'The notification was not dismissed. Please try again.')
        }
      } catch (error) {
        console.error('Error dismissing notification:', error)
        setDismissError('The notification was not dismissed. Please try again.')
      }
    }

    list.addEventListener('click', handleDismiss)
    return () => list.removeEventListener('click', handleDismiss)
  }, [notificationList, begin])

  if (!notificationsData) {
    return (
      <NodeletContainer
        id={props.id}
        title="Notifications"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        <div className="notifications__empty">
          No notifications configured
        </div>
      </NodeletContainer>
    )
  }

  return (
    <NodeletContainer
      id={props.id}
      title="Notifications"
      showNodelet={props.showNodelet}
      nodeletIsOpen={props.nodeletIsOpen}
    >
      {shouldShowSettings && (
        <div className="notifications__setup-box">
          <strong>Configure notifications</strong>
          <p className="notifications__setup-text">
            You haven't configured any notifications yet. Click the settings link below to get started.
          </p>
        </div>
      )}

      <ErrorNote>{dismissError}</ErrorNote>

      {hasNotifications ? (
        <ul ref={listRef} id="notifications_list">
          {notificationList.map((notification, index) => (
            <li
              key={notification.notified_id || index}
              className={`notified_${notification.notified_id}`}
            >
              <button
                className={`dismiss notified_${notification.notified_id} notifications__dismiss-btn`}
                title="dismiss notification"
                aria-label="Dismiss notification"
              >
                ×
              </button>
              <ParseLinks text={notification.text} />
            </li>
          ))}
        </ul>
      ) : (
        <div className="notifications__empty">
          {shouldShowSettings ? 'Configure notifications to get started' : 'No new notifications'}
        </div>
      )}

      <div className="nodeletfoot notifications__foot">
        <a href={settingsUrl}>Notification settings</a>
      </div>
    </NodeletContainer>
  )
}

export default Notifications
