import React, { useEffect, useRef, useState, useCallback } from 'react'
import NodeletContainer from '../NodeletContainer'
import ParseLinks from '../ParseLinks'
import { usePolling } from '../../hooks/usePolling'
import { useLatestRequest } from '../../hooks/useLatestRequest'

const Notifications = (props) => {
  const { notificationsData: initialData } = props
  const listRef = useRef(null)

  // Track current notifications (can be updated after dismiss)
  const [notificationsData, setNotificationsData] = useState(initialData)
  const [loading, setLoading] = useState(false)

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
      const response = await fetch('/api/notifications/', {
        credentials: 'include',
        headers: {
          'X-Ajax-Idle': '1'
        }
      })

      if (response.ok) {
        const data = await response.json()
        if (isLatest()) setNotificationsData(data)
      }
    } catch (error) {
      console.error('Error loading notifications:', error)
    } finally {
      setLoading(false)
    }
  }, [loading, begin])

  usePolling(loadNotifications, 120000, { isOpen: props.nodeletIsOpen })

  const { notifications, showSettings } = notificationsData || {}

  // Ensure notifications is always an array and never display empty array as "0"
  const notificationList = Array.isArray(notifications) ? notifications : []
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
    if (!listRef.current) return

    const handleDismiss = async (event) => {
      const target = event.target
      if (!target.classList.contains('dismiss')) return

      event.preventDefault()

      // Extract notified_id from the dismiss button's class (format: "dismiss notified_123")
      const classMatch = target.className.match(/notified_(\d+)/)
      if (!classMatch) return

      const notifiedId = parseInt(classMatch[1], 10)

      try {
        const response = await fetch('/api/notifications/dismiss', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ notified_id: notifiedId }),
          credentials: 'same-origin'
        })

        if (response.ok) {
          const data = await response.json()
          // Update notifications with server response (contains updated HTML-rendered notifications)
          if (data.notifications) {
            begin() // a poll already on its way may still have the one just dismissed
            setNotificationsData(prev => ({
              ...prev,
              notifications: data.notifications
            }))
          }
        } else {
          console.error('Failed to dismiss notification:', await response.text())
        }
      } catch (error) {
        console.error('Error dismissing notification:', error)
      }
    }

    listRef.current.addEventListener('click', handleDismiss)
    return () => {
      if (listRef.current) {
        listRef.current.removeEventListener('click', handleDismiss)
      }
    }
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
