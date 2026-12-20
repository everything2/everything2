import React from 'react'
import Modal from 'react-modal'

import { createRoot } from 'react-dom/client'
import { setupGlobalErrorHandlers } from './utils/reportClientError'
import { setupAnalytics } from './utils/analytics'
import { normalizeIntKeys } from './utils/normalizeE2'
import { setLastNodeCookie, clearLastNodeCookie } from './utils/softlinkCookie'

import PageLayout from './components/PageLayout'

// Set up global error handlers for uncaught errors
setupGlobalErrorHandlers()

// Softlinks: following a link in the main body of an e2node (or a writeup, which counts as its
// e2node) tells the next page where the member came from. Sidebar and nodelet links are casual
// browsing, not topic connections. Uses event delegation since #mainbody is rendered by React.
function setupSoftlinkTracking(softlinkFrom) {
  if (!softlinkFrom) return

  document.addEventListener('click', (event) => {
    const link = event.target.closest('a')
    if (!link || !link.href || !link.closest('#mainbody')) return
    // Only links that leave the page for another one on the site
    const url = new URL(link.href, window.location.href)
    if (url.origin !== window.location.origin) return
    if (url.pathname === window.location.pathname && url.search === window.location.search) return
    setLastNodeCookie(softlinkFrom)
  })
}

// Wait for window.e2 to be available before rendering
function initReact() {
  // Check if e2 is available (set by Mason template as global variable)
  if (typeof e2 === 'undefined') {
    // Try again after a short delay
    setTimeout(initReact, 50)
    return
  }

  // Coerce integer-valued strings (ids/counts/flags) to real numbers across the blob.
  // The server no longer types these -- moved client-side as the #4381 interim (#4383 to undo).
  normalizeIntKeys(e2)

  // This page has had its softlink (if the click that led here made one); start fresh
  clearLastNodeCookie()
  setupSoftlinkTracking(e2.softlink_from)

  // Initialize Google Analytics 4 tracking
  setupAnalytics(e2.guest === 1)

  // Find the page root container
  const pageContainer = document.getElementById('e2-react-page-root')
  if (!pageContainer) {
    console.error('e2-react-page-root not found, cannot render PageLayout')
    return
  }

  // Set app element for react-modal accessibility
  // Use the page container since React renders the entire body
  Modal.setAppElement(pageContainer)

  // Render PageLayout - single React tree rendering entire page body
  const pageRoot = createRoot(pageContainer)
  pageRoot.render(<PageLayout e2={e2} />)
}

// Initialize React
initReact()
