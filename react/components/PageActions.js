import React, { useState, useEffect } from 'react'
import { FaStar, FaRegStar, FaBookmark, FaRegBookmark } from 'react-icons/fa'
import { AddToCategoryButton } from './AddToCategoryModal'
import { AddToWeblogButton } from './AddToWeblogModal'

/**
 * PageActions - Global action buttons for a page
 *
 * Renders bookmark, editor cool, add to category, and add to page buttons.
 * Uses global context (window.e2) for user and node information.
 *
 * Previously rendered by page_actions htmlcode in htmlcode.pm via legacy container.
 * Now rendered as a React component in the page header area.
 *
 * Shows buttons based on:
 * - Bookmark: All logged-in users
 * - Editor cool: Editors only, for e2node/superdoc/superdocnolinks/document types
 * - Add to category: All logged-in users (level > 1 or editor)
 * - Add to page (weblog): Logged-in users with weblog permissions, document-family types
 */
const PageActions = () => {
  const [mounted, setMounted] = useState(false)
  const [error, setError] = useState(null)

  useEffect(() => {
    setMounted(true)
  }, [])

  if (!mounted) return null

  // Get user and node from global context
  const e2 = window.e2 || {}
  const user = e2.user || {}
  const node = e2.node || {}

  // No actions for guests
  if (user.guest) return null

  // Determine which actions to show based on node type and user permissions
  const nodeType = node.type || ''

  // Editor cool types: e2node, superdoc, superdocnolinks, document
  const edcoolTypes = ['e2node', 'superdoc', 'superdocnolinks', 'document']
  const showEdcool = user.editor && edcoolTypes.includes(nodeType)

  // Bookmark: logged-in users, but only where the node allows it. The server sets
  // node.can_bookmark (false on disable_bookmark nodes: front page, superdocs,
  // writeups). Treat a missing flag as allowed so older payloads don't regress.
  const showBookmark = !user.guest && node.can_bookmark !== false

  // Category: all logged-in users (level > 1 or editor, server validates)
  const showCategory = !user.guest

  // Weblog: only for document-family types (writeup, draft, document, superdoc, etc.)
  // AND user must have weblog permissions (checked by API)
  // The legacy check was: sqltablelist =~ /document/
  // Document-family types that can be added to weblogs:
  const weblogTypes = ['writeup', 'draft', 'document', 'superdoc', 'superdocnolinks', 'e2node']
  const showWeblog = !user.guest && weblogTypes.includes(nodeType)

  // Nothing to show
  if (!showBookmark && !showEdcool && !showCategory && !showWeblog) {
    return null
  }

  return (
    <div className={`page-actions action-btn-row${error ? ' page-actions--error' : ''}`} data-reader-ignore="true">
      {showEdcool && (
        <EditorCoolButton nodeId={node.node_id} onError={setError} />
      )}
      {showBookmark && (
        <BookmarkButton nodeId={node.node_id} onError={setError} />
      )}
      {showCategory && (
        <AddToCategoryButton
          nodeId={node.node_id}
          nodeTitle={node.title}
          nodeType={nodeType}
          user={user}
        />
      )}
      {showWeblog && (
        <AddToWeblogButton
          nodeId={node.node_id}
          nodeTitle={node.title}
          nodeType={nodeType}
          user={user}
        />
      )}
      {error && <p className="inline-error" role="alert">{error}</p>}
    </div>
  )
}

/**
 * EditorCoolButton - Toggle editor cool (endorsement) on a node
 * Fetches initial state from server
 */
const EditorCoolButton = ({ nodeId, onError }) => {
  const [isCooled, setIsCooled] = useState(false)
  // Only the editor who cooled a node can uncool it (the server decides; see can_uncool)
  const [canUncool, setCanUncool] = useState(true)
  const [cooledBy, setCooledBy] = useState(null)
  const [isLoading, setIsLoading] = useState(true)

  const applyState = (data) => {
    setIsCooled(!!data.edcooled)
    setCanUncool(!data.edcooled || !!data.can_uncool)
    setCooledBy(data.edcooled_by?.title || null)
  }

  // Fetch initial state
  useEffect(() => {
    const fetchState = async () => {
      try {
        const response = await fetch(`/api/cool/edcool/${nodeId}/status`)
        const data = await response.json()
        if (data.success) {
          applyState(data)
        }
      } catch (error) {
        console.error('Error fetching editor cool status:', error)
      } finally {
        setIsLoading(false)
      }
    }
    fetchState()
  }, [nodeId])

  const handleToggle = async () => {
    if (isLoading) return
    setIsLoading(true)
    onError(null)

    try {
      const response = await fetch(`/api/cool/edcool/${nodeId}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' }
      })

      const data = await response.json()

      if (!data.success) {
        throw new Error(data.error || 'Failed to toggle editor cool')
      }

      applyState(data)
    } catch (error) {
      console.error('Error toggling editor cool:', error)
      onError(`Failed to toggle editor cool: ${error.message}`)
    } finally {
      setIsLoading(false)
    }
  }

  return (
    <button
      onClick={handleToggle}
      disabled={isLoading || !canUncool}
      title={
        !isCooled ? 'Add editor cool (endorsement)'
          : !canUncool ? `Editor cooled by ${cooledBy || 'another editor'}`
            : 'Remove editor cool'
      }
      className={`icon-btn e2-action-chip${isCooled ? ' icon-btn--gold' : ''}`}
    >
      {isCooled ? <FaStar /> : <FaRegStar />}
      <span className="e2-action-chip__label">{isCooled ? 'Cooled' : 'Editor Cool'}</span>
    </button>
  )
}

/**
 * BookmarkButton - Toggle bookmark on a node
 * Fetches initial state from server
 */
const BookmarkButton = ({ nodeId, onError }) => {
  const [isBookmarked, setIsBookmarked] = useState(false)
  const [isLoading, setIsLoading] = useState(true)

  // Fetch initial state
  useEffect(() => {
    const fetchState = async () => {
      try {
        const response = await fetch(`/api/cool/bookmark/${nodeId}/status`)
        const data = await response.json()
        if (data.success) {
          setIsBookmarked(data.bookmarked)
        }
      } catch (error) {
        console.error('Error fetching bookmark status:', error)
      } finally {
        setIsLoading(false)
      }
    }
    fetchState()
  }, [nodeId])

  const handleToggle = async () => {
    if (isLoading) return

    // Optimistic update
    const newState = !isBookmarked
    setIsBookmarked(newState)
    setIsLoading(true)
    onError(null)

    try {
      const response = await fetch(`/api/cool/bookmark/${nodeId}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' }
      })

      const data = await response.json()

      if (!data.success) {
        throw new Error(data.error || 'Failed to toggle bookmark')
      }

      // Verify server state matches
      if (data.bookmarked !== newState) {
        setIsBookmarked(data.bookmarked)
      }
    } catch (error) {
      // Revert on error
      setIsBookmarked(!newState)
      console.error('Error toggling bookmark:', error)
      onError(`Failed to toggle bookmark: ${error.message}`)
    } finally {
      setIsLoading(false)
    }
  }

  return (
    <button
      onClick={handleToggle}
      disabled={isLoading}
      title={isBookmarked ? 'Remove bookmark' : 'Bookmark this page'}
      className={`icon-btn e2-action-chip${isBookmarked ? ' icon-btn--active' : ''}`}
    >
      {isBookmarked ? <FaBookmark /> : <FaRegBookmark />}
      <span className="e2-action-chip__label">{isBookmarked ? 'Bookmarked' : 'Bookmark'}</span>
    </button>
  )
}

export default PageActions
