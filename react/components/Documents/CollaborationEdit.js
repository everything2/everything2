import React, { useState, useCallback, useEffect, useRef } from 'react'
import { useEditor, EditorContent } from '@tiptap/react'
import { getE2EditorExtensions } from '../Editor/useE2Editor'
import { convertToE2Syntax } from '../Editor/E2LinkExtension'
import { convertRawBracketsToEntities } from '../Editor/RawBracketExtension'

import MenuBar from '../Editor/MenuBar'
import EditorModeToggle from '../Editor/EditorModeToggle'
import LinkNode from '../LinkNode'
import ConfirmActionModal from '../ConfirmActionModal'
import { FaUsers, FaUser, FaLock, FaSave, FaSpinner, FaTrash, FaEye, FaLockOpen, FaGlobe, FaTimes, FaSearch } from 'react-icons/fa'
import { useAutocompleteSearch } from '../../hooks/useAutocompleteSearch'
import { useClickOutside } from '../../hooks/useClickOutside'
import '../Editor/E2Editor.css'
import { loadEditorContent, prepareEditorContent } from '../Editor/setEditorContent'
import { pressable } from '../../utils/pressable'
import api from '../../utils/api'
import Loading from '../Loading'

/**
 * CollaborationEdit - Edit page for collaboration nodes
 *
 * Features:
 * - Lock status display (always locked by current user in edit mode)
 * - TipTap rich editor with Rich/HTML toggle
 * - Public/private toggle
 * - Member management (admin/CE only)
 * - Save/unlock actions
 */

// Get initial editor mode from localStorage
const getInitialEditorMode = () => {
  try {
    const stored = localStorage.getItem('e2_editor_mode')
    if (stored === 'html') return 'html'
  } catch (e) {
    // localStorage may not be available
  }
  return 'rich'
}

// Opening the form takes the lock. The text comes with it: someone may have saved since the page was made.
const CollaborationEdit = ({ data, user }) => {
  const id = data?.collaboration?.node_id
  const [lock, setLock] = useState(null)

  useEffect(() => {
    if (!id) return
    api.post(`/api/collaborations/${id}/action/lock`)
      .catch(() => ({ error: 'Could not open it for editing. Please try again.' }))
      .then(setLock)
  }, [id])

  if (!data) return null
  if (!lock) return <div className="collab-edit"><Loading /></div>
  if (!lock.success) {
    return (
      <div className="collab-edit">
        <div className="collab-edit__message collab-edit__message--error" role="alert">{lock.error}</div>
        <p><a href={`/node/${id}`} className="collab-edit__display-link">Back to {data.collaboration.title}</a></p>
      </div>
    )
  }

  const collaboration = { ...data.collaboration, doctext: lock.doctext, public: lock.public }
  return <CollaborationEditForm data={{ ...data, collaboration }} user={user} />
}

const CollaborationEditForm = ({ data, user }) => {
  const {
    collaboration,
    members: initialMembers,
    can_manage_members
  } = data

  const [isPublic, setIsPublic] = useState(collaboration.public === 1)
  const [members, setMembers] = useState(initialMembers || [])
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState(null)
  const [editorMode, setEditorMode] = useState(getInitialEditorMode)
  const [htmlContent, setHtmlContent] = useState(collaboration.doctext || '')

  // Member management state (admin/CE only)
  const [searchQuery, setSearchQuery] = useState('')
  const [addingMember, setAddingMember] = useState(false)
  const searchContainerRef = useRef(null)

  // Members ref so the (memoized) search callback can read the
  // current local member list when filtering out already-added rows.
  const membersRef = useRef([])

  // Debounce / abort / stale-guard live in useAutocompleteSearch.
  const collaborationId = collaboration.node_id
  const searchMembers = useCallback(async (query, { signal }) => {
    const data = await api.get(`/api/node_search?q=${encodeURIComponent(query)}&scope=group_addable&group_id=${collaborationId}`, {}, { signal })
    if (!data.success) return []
    const currentIds = new Set(membersRef.current.map(m => m.node_id))
    return data.results.filter(r => !currentIds.has(r.node_id))
  }, [collaborationId])
  const {
    results: searchResults,
    setResults: setSearchResults,
    loading: isSearching,
    triggerSearch,
    clearResults: clearSearchResults,
  } = useAutocompleteSearch({ search: searchMembers, debounceMs: 300 })

  // Delete confirmation modal state
  const [showDeleteModal, setShowDeleteModal] = useState(false)
  const [isDeleting, setIsDeleting] = useState(false)

  // Changed since it was opened or last saved. Loading text into the editor doesn't count
  const unsaved = useRef(false)
  const [askUnlock, setAskUnlock] = useState(false)
  const [removing, setRemoving] = useState(null)

  // Initialize TipTap editor
  const editor = useEditor({
    extensions: getE2EditorExtensions(),
    content: prepareEditorContent(collaboration.doctext),
    onUpdate: () => { unsaved.current = true },
    editorProps: {
      attributes: {
        class: 'e2-editor-content'
      }
    }
  })

  // Set initial HTML content for HTML mode
  useEffect(() => {
    setHtmlContent(collaboration.doctext || '')
  }, [collaboration.doctext])

  // Keep membersRef synced for the search callback.
  useEffect(() => { membersRef.current = members }, [members])

  useClickOutside(searchContainerRef, clearSearchResults)

  // Live search for members
  const handleSearch = (query) => {
    setSearchQuery(query)
    triggerSearch(query)
  }

  // Handle mode toggle
  const handleModeToggle = useCallback(() => {
    const newMode = editorMode === 'rich' ? 'html' : 'rich'

    if (editor) {
      if (editorMode === 'rich') {
        // Switching to HTML - capture rich content
        const html = editor.getHTML()
        const withEntities = convertRawBracketsToEntities(html)
        setHtmlContent(convertToE2Syntax(withEntities))
      } else {
        // Switching to rich - load HTML into editor
        loadEditorContent(editor, htmlContent)
      }
    }

    setEditorMode(newMode)

    // Save preference to localStorage
    try {
      localStorage.setItem('e2_editor_mode', newMode)
    } catch (e) {
      // localStorage may not be available
    }

    // Persist to server
    api.post('/api/preferences/set', { tiptap_editor_raw: newMode === 'html' ? 1 : 0 }).catch(err => console.error('Failed to save editor mode preference:', err))
  }, [editor, editorMode, htmlContent])

  // Get current doctext content - called at save time
  const getCurrentDoctext = () => {
    if (editorMode === 'html') {
      return htmlContent
    }
    if (editor) {
      const html = editor.getHTML()
      const withEntities = convertRawBracketsToEntities(html)
      return convertToE2Syntax(withEntities)
    }
    return ''
  }

  // Handle HTML textarea change
  const handleHtmlChange = useCallback((e) => {
    setHtmlContent(e.target.value)
    unsaved.current = true
    setMessage(null)
  }, [])

  const handleSave = async () => {
    // Don't save if editor isn't ready in rich mode
    if (editorMode === 'rich' && !editor) {
      setMessage({ type: 'error', text: 'Editor is still loading, please wait...' })
      return
    }

    setSaving(true)
    setMessage(null)

    const doctext = getCurrentDoctext()
    unsaved.current = false // what they write while it's being saved counts

    try {
      const result = await api.post(`/api/collaborations/${collaboration.node_id}/action/save`, { doctext, public: isPublic ? 1 : 0 })

      if (result.success) {
        setMessage({ type: 'success', text: 'Saved successfully!' })
      } else {
        unsaved.current = true
        setMessage({ type: 'error', text: result.error || 'Failed to save' })
      }
    } catch (err) {
      unsaved.current = true
      setMessage({ type: 'error', text: 'Network error: ' + err.message })
    } finally {
      setSaving(false)
    }
  }

  const handleUnlock = async () => {
    try {
      const result = await api.post(`/api/collaborations/${collaboration.node_id}/action/unlock`)

      if (result.success) {
        // Redirect to display page
        window.location.href = `/node/${collaboration.node_id}`
      } else {
        setMessage({ type: 'error', text: result.error || 'Failed to unlock' })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'Network error: ' + err.message })
    }
  }

  const handleAddMember = async (selectedMember) => {
    if (!selectedMember) return

    setAddingMember(true)
    setMessage(null)

    try {
      const result = await api.post(`/api/collaborations/${collaboration.node_id}/action/addmember`, { name: selectedMember.title })

      if (result.success) {
        setMembers(result.members || members)
        setSearchQuery('')
        setSearchResults([])
        setMessage({ type: 'success', text: `Added ${selectedMember.title}` })
      } else {
        setMessage({ type: 'error', text: result.error || 'Failed to add member' })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'Network error: ' + err.message })
    } finally {
      setAddingMember(false)
    }
  }

  const handleRemoveMember = async (memberId) => {
    try {
      const result = await api.post(`/api/collaborations/${collaboration.node_id}/action/removemember`, { node_id: memberId })

      if (result.success) {
        setMembers(result.members || members.filter(m => m.node_id !== memberId))
        setMessage({ type: 'success', text: 'Member removed' })
      } else {
        setMessage({ type: 'error', text: result.error || 'Failed to remove member' })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'Network error: ' + err.message })
    }
  }

  const handleDelete = async () => {
    setIsDeleting(true)
    // Delete via the collaborations API (was op=nuke). #4335 Phase 2.
    try {
      const data = await api.post(`/api/collaborations/${collaboration.node_id}/action/delete`)
      if (data.success) {
        // Back to the collaboration index (E2 Collaboration Nodes superdoc)
        window.location.href = '/node/1256403'
        return
      }
      setMessage({ type: 'error', text: data.error || 'Failed to delete collaboration' })
    } catch (err) {
      setMessage({ type: 'error', text: 'Network error: ' + err.message })
    }
    setIsDeleting(false)
  }

  return (
    <div className="collab-edit">
      {/* Header */}
      <div className="collab-edit__header">
        <FaUsers className="collab-edit__header-icon" />
        <span className="collab-edit__header-title">Edit Collaboration: {collaboration.title}</span>
        <div className="collab-edit__header-actions">
          <a href={`/node/${collaboration.node_id}`} className="collab-edit__display-link">
            <FaEye className="collab-edit__icon-margin" />
            display
          </a>
          <button onClick={() => (unsaved.current ? setAskUnlock(true) : handleUnlock())} className="collab-edit__unlock-btn">
            <FaLockOpen className="collab-edit__icon-margin" />
            unlock
          </button>
          {!!user.admin && (
            <button
              onClick={() => setShowDeleteModal(true)}
              className="collab-edit__delete-btn"
            >
              <FaTrash className="collab-edit__icon-margin" />
              delete
            </button>
          )}
        </div>
      </div>

      {/* Lock status */}
      <div className="collab-edit__lock-status">
        <FaLock className="collab-edit__lock-icon" />
        <span>Locked by you</span>
        <span className="collab-edit__lock-hint">
          (Lock expires after 15 minutes of inactivity)
        </span>
      </div>

      {/* Message */}
      {message && (
        <div className={`collab-edit__message collab-edit__message--${message.type}`}>
          {message.text}
        </div>
      )}

      {/* Members section (admin/CE only) */}
      {!!can_manage_members && (
        <div className="collab-edit__members">
          <h3 className="collab-edit__section-title">
            <FaUsers />
            Allowed Users/Groups
          </h3>
          <div className="collab-edit__members-list">
            {members.map(member => (
              <span key={member.node_id} className="collab-edit__member-chip">
                <LinkNode {...member} type={member.type} />
                <button
                  onClick={() => setRemoving(member)}
                  className="collab-edit__member-remove"
                  title={`Remove ${member.title}`}
                >
                  <FaTimes />
                </button>
              </span>
            ))}
          </div>
          <div className="collab-edit__search" ref={searchContainerRef}>
            <div className="collab-edit__search-input-wrapper">
              <FaSearch className="collab-edit__search-icon" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => handleSearch(e.target.value)}
                placeholder="Search for users or usergroups..."
                className="collab-edit__search-input"
                disabled={addingMember}
              />
              {isSearching && <FaSpinner className="fa-spin collab-edit__search-spinner" />}
            </div>
            {searchResults.length > 0 && (
              <div className="collab-edit__search-results">
                {searchResults.map(result => (
                  <div
                    key={result.node_id}
                    className="collab-edit__search-result"
                    {...pressable(() => handleAddMember(result))}
                  >
                    {result.type === 'usergroup' ? (
                      <FaUsers className="collab-edit__result-icon--usergroup" />
                    ) : (
                      <FaUser className="collab-edit__result-icon--user" />
                    )}
                    <span>{result.title}</span>
                    <span className="collab-edit__result-type">{result.type}</span>
                  </div>
                ))}
              </div>
            )}
            {searchQuery.length >= 2 && !isSearching && searchResults.length === 0 && (
              <div className="collab-edit__no-results">
                No users or usergroups found matching "{searchQuery}"
              </div>
            )}
          </div>
        </div>
      )}

      {/* Public toggle */}
      <div className="collab-edit__public-toggle">
        <label className="collab-edit__checkbox-label">
          <input
            type="checkbox"
            checked={isPublic}
            onChange={(e) => { setIsPublic(e.target.checked); unsaved.current = true }}
          />
          <FaGlobe className={`collab-edit__public-icon ${isPublic ? 'collab-edit__public-icon--active' : 'collab-edit__public-icon--inactive'}`} />
          Public (visible to everyone, even without access)
        </label>
      </div>

      {/* Editor */}
      <div className="collab-edit__editor">
        <div className="collab-edit__editor-header">
          <label className="collab-edit__label">Content:</label>
          <EditorModeToggle
            mode={editorMode}
            onToggle={handleModeToggle}
            disabled={saving}
          />
        </div>

        {editorMode === 'rich' ? (
          <div className="collab-edit__editor-container">
            <MenuBar editor={editor} />
            <div className="e2-editor-wrapper e2-editor-wrapper--padded collab-edit__editor-min-height">
              <EditorContent editor={editor} />
            </div>
          </div>
        ) : (
          <textarea
            value={htmlContent}
            onChange={handleHtmlChange}
            placeholder="Enter HTML content here..."
            aria-label="Content (HTML)"
            className="collab-edit__html-textarea"
            spellCheck={false}
          />
        )}
      </div>

      {/* Save button */}
      <div className="collab-edit__button-row">
        <button
          onClick={handleSave}
          disabled={saving}
          className="collab-edit__save-btn"
        >
          {saving ? <FaSpinner className="fa-spin" /> : <FaSave />}
          <span className="collab-edit__save-btn-text">{saving ? 'Saving...' : 'Save Changes'}</span>
        </button>
      </div>

      <ConfirmActionModal
        isOpen={Boolean(removing)}
        onClose={() => setRemoving(null)}
        onConfirm={() => handleRemoveMember(removing.node_id)}
        title="Remove Member"
        message={`Remove ${removing?.title} from this collaboration?`}
        confirmLabel="Remove"
        closeOnConfirm
      />

      <ConfirmActionModal
        isOpen={askUnlock}
        onClose={() => setAskUnlock(false)}
        onConfirm={handleUnlock}
        title="Unlock without saving"
        message="Your latest changes haven't been saved. Unlocking leaves this page, and they will be lost."
        confirmLabel="Unlock anyway"
        closeOnConfirm
      />

      {/* Delete confirmation modal */}
      <ConfirmActionModal
        isOpen={showDeleteModal}
        onClose={() => setShowDeleteModal(false)}
        onConfirm={handleDelete}
        title="Delete Collaboration"
        message={`Do you really want to delete this collaboration "${collaboration.title}"? This action cannot be undone.`}
        confirmLabel="Delete"
        confirmStyle="danger"
        isSubmitting={isDeleting}
      />
    </div>
  )
}

export default CollaborationEdit
