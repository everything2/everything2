import React, { useState, useEffect, useCallback, useRef } from 'react'
import { useEditor, EditorContent } from '@tiptap/react'
import {
  DndContext,
  closestCenter,
  KeyboardSensor,
  PointerSensor,
  useSensor,
  useSensors,
} from '@dnd-kit/core'
import {
  arrayMove,
  SortableContext,
  sortableKeyboardCoordinates,
  useSortable,
  verticalListSortingStrategy,
} from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import { getE2EditorExtensions } from '../Editor/useE2Editor'
import { convertToE2Syntax } from '../Editor/E2LinkExtension'
import { MAX_EMAIL_LENGTH, MAX_REALNAME_LENGTH } from '../../utils/emailRules'
import PendingEmailNotice from '../PendingEmailNotice'
import { convertRawBracketsToEntities } from '../Editor/RawBracketExtension'
import MenuBar from '../Editor/MenuBar'
import PreviewContent from '../Editor/PreviewContent'
import EditorModeToggle from '../Editor/EditorModeToggle'
import SettingsNavigation from '../SettingsNavigation'
import LinkNode from '../LinkNode'
import CurrentPasswordModal, { describeCredentialChange } from '../CurrentPasswordModal'
import '../Editor/E2Editor.css'
import { loadEditorContent } from '../Editor/setEditorContent'

// Homenode image uploads: keep in sync with Everything::HomenodeImage ($MAX_UPLOAD_BYTES and
// the accepted formats). The server is the authority; these only give quick feedback.
export const MAX_UPLOAD_BYTES = 12 * 1024 * 1024
const IMAGE_ACCEPT = 'image/jpeg,image/png,image/gif,image/webp,image/heic,image/heif,.heic,.heif'
const ACCEPTED_IMAGE_TYPES = /^image\/(jpeg|jpg|pjpeg|png|gif|webp|heic|heif|avif)$/i
export const isAcceptedImageFile = (file) =>
  ACCEPTED_IMAGE_TYPES.test(file.type || '') || (!file.type && /\.(heic|heif)$/i.test(file.name || ''))

/**
 * SortableBookmarkItem - Draggable bookmark item with remove button
 */
function SortableBookmarkItem({ id, title, onRemove }) {
  const {
    attributes,
    listeners,
    setNodeRef,
    transform,
    transition,
    isDragging,
  } = useSortable({ id })

  // Dynamic styles for drag transform (must be inline for DnD kit)
  const dragStyle = {
    transform: CSS.Transform.toString(transform),
    transition,
    opacity: isDragging ? 0.5 : 1,
  }

  return (
    <div
      ref={setNodeRef}
      className={`user-edit-bookmark-item${isDragging ? ' user-edit-bookmark-item--dragging' : ''}`}
      style={dragStyle}
    >
      <div className="user-edit-bookmark-content" {...attributes} {...listeners}>
        <span className="user-edit-bookmark-handle">☰</span>
        <LinkNode nodeId={id} title={title} />
      </div>
      <button
        onClick={(e) => {
          e.stopPropagation()
          onRemove(id)
        }}
        className="user-edit-bookmark-remove"
        title="Remove bookmark"
      >
        ×
      </button>
    </div>
  )
}

/**
 * UserEdit - Edit page for user nodes (homenodes)
 *
 * Migrated from Everything::Delegation::htmlpage::classic_user_edit_page
 * Uses TipTap editor with live preview for the bio field.
 * Uses shared EditorModeToggle component for UI consistency.
 *
 * This page can be used by:
 * - Users editing their own profile
 * - Admins editing other users' profiles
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

const UserEdit = ({ data }) => (data?.user ? <UserEditForm data={data} /> : null)

const UserEditForm = ({ data }) => {
  // Form state
  const [formData, setFormData] = useState({
    realname: '',
    email: '',
    passwd: '',
    user_doctext: '',
    mission: '',
    specialties: '',
    employment: '',
    motto: ''
  })
  const [confirmPasswd, setConfirmPasswd] = useState('')
  // The current-password prompt for password/email changes (#4637)
  const [passwordModalOpen, setPasswordModalOpen] = useState(false)
  const [passwordModalError, setPasswordModalError] = useState(null)
  // Profile fields as the server has them: page load, then each successful save. Dirty
  // detection compares against this, so a save clears the unsaved-changes state.
  const [savedProfile, setSavedProfile] = useState(null)
  // A new email address waiting for confirmation from that address (#4908)
  const [pendingEmail, setPendingEmail] = useState(data?.user?.pending_email || '')
  const [removeImage, setRemoveImage] = useState(false)
  const [selectedFile, setSelectedFile] = useState(null)
  const [uploadStatus, setUploadStatus] = useState(null)
  const [uploading, setUploading] = useState(false)
  const [newImage, setNewImage] = useState(null) // Uploaded since the page was opened
  const [bookmarks, setBookmarks] = useState([])
  const [removedBookmarks, setRemovedBookmarks] = useState(new Set())
  const [savedBookmarkOrder, setSavedBookmarkOrder] = useState(null) // Track last saved order
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState(null)
  const [success, setSuccess] = useState(null)
  const [previewTrigger, setPreviewTrigger] = useState(0)
  const [isDirty, setIsDirty] = useState(false)
  const [bioModified, setBioModified] = useState(false) // Track if user has modified the bio
  const editorInitialized = useRef(false) // Track if editor has been initialized with content

  // Check if passwords match (both empty counts as matching)
  const passwordsMatch = formData.passwd === confirmPasswd
  const hasPasswordInput = formData.passwd.length > 0 || confirmPasswd.length > 0
  // Changing your password or email needs your current password (the API enforces it too).
  const savedEmail = savedProfile ? savedProfile.email : (data?.user?.email || '')
  const passwordChanging = formData.passwd.length > 0
  const emailChanging = formData.email !== savedEmail
  const needsCurrentPassword = passwordChanging || emailChanging

  // Editor mode state - uses localStorage for persistence
  const [editorMode, setEditorMode] = useState(getInitialEditorMode)
  const [htmlContent, setHtmlContent] = useState('')

  // Initialize TipTap editor
  const editor = useEditor({
    extensions: getE2EditorExtensions(),
    content: '',
    onUpdate: () => {
      setPreviewTrigger(prev => prev + 1)
      // Mark bio as modified when user edits (skip initial content set)
      if (editorInitialized.current) {
        setBioModified(true)
      }
    }
  })

  // Drag-and-drop sensors for bookmark reordering
  const sensors = useSensors(
    useSensor(PointerSensor),
    useSensor(KeyboardSensor, {
      coordinateGetter: sortableKeyboardCoordinates,
    })
  )

  // Initialize form data from user profile
  useEffect(() => {
    if (data?.user) {
      const doctext = data.user.doctext || ''
      setFormData({
        realname: data.user.realname || '',
        email: data.user.email || '',
        passwd: '',
        user_doctext: doctext,
        mission: data.user.mission || '',
        specialties: data.user.specialties || '',
        employment: data.user.employment || '',
        motto: data.user.motto || ''
      })

      // Set editor content (both rich and HTML modes). setEditorContent skips a destroyed editor
      // (useEditor can hand one back on first render); the replacement re-runs this effect.
      if (loadEditorContent(editor, doctext)) {
        // Mark editor as initialized after content is set (so onUpdate events are tracked as user edits)
        setTimeout(() => {
          editorInitialized.current = true
        }, 0)
      }
      setHtmlContent(doctext)

      // Initialize bookmarks array
      if (data.user.bookmarks && data.user.bookmarks.length > 0) {
        setBookmarks(data.user.bookmarks)
      }
    }
  }, [data?.user, editor])

  // Track if form has unsaved changes since the last save (or page load)
  useEffect(() => {
    if (!data?.user) return

    const baseline = savedProfile || {
      realname: data.user.realname || '',
      email: data.user.email || '',
      mission: data.user.mission || '',
      specialties: data.user.specialties || '',
      employment: data.user.employment || '',
      motto: data.user.motto || ''
    }

    const formChanged =
      formData.realname !== baseline.realname ||
      formData.email !== baseline.email ||
      formData.passwd !== '' ||
      formData.mission !== baseline.mission ||
      formData.specialties !== baseline.specialties ||
      formData.employment !== baseline.employment ||
      formData.motto !== baseline.motto ||
      removeImage

    // Check if bookmarks changed (removed or reordered)
    // Use savedBookmarkOrder as baseline if we've saved, otherwise use original data
    const baselineBookmarkIds = savedBookmarkOrder || (data.user.bookmarks || []).map(b => b.node_id)
    const currentBookmarkIds = bookmarks.map(b => b.node_id)
    const bookmarksChanged = removedBookmarks.size > 0 ||
      JSON.stringify(baselineBookmarkIds) !== JSON.stringify(currentBookmarkIds)

    setIsDirty(formChanged || bookmarksChanged || bioModified)
  }, [formData, removeImage, bookmarks, removedBookmarks, savedBookmarkOrder, savedProfile, data?.user, bioModified])

  // Warn about unsaved changes on navigation
  useEffect(() => {
    const handleBeforeUnload = (e) => {
      if (isDirty) {
        e.preventDefault()
        e.returnValue = ''
      }
    }

    window.addEventListener('beforeunload', handleBeforeUnload)
    return () => window.removeEventListener('beforeunload', handleBeforeUnload)
  }, [isDirty])

  const { viewer, can_have_image } = data
  const user = newImage ? { ...data.user, ...newImage } : data.user

  // Determine if this is the user editing their own profile
  // Use == for comparison since viewer.node_id may be string while user.node_id is number
  const isOwnProfile = viewer && user && String(viewer.node_id) === String(user.node_id)

  const handleInputChange = (e) => {
    const { name, value } = e.target
    setFormData(prev => ({
      ...prev,
      [name]: value
    }))
  }

  // Handle HTML textarea changes
  const onHtmlChange = (e) => {
    setHtmlContent(e.target.value)
    setPreviewTrigger(prev => prev + 1)
    setBioModified(true)
  }

  // Toggle between Rich and HTML modes
  const toggleMode = useCallback(() => {
    const newMode = editorMode === 'rich' ? 'html' : 'rich'

    if (editorMode === 'rich' && editor && !editor.isDestroyed) {
      // Switching to HTML mode - capture current rich content
      const html = editor.getHTML()
      const withEntities = convertRawBracketsToEntities(html)
      setHtmlContent(convertToE2Syntax(withEntities))
    } else if (editorMode === 'html' && editor && !editor.isDestroyed) {
      // Switching to rich mode - load HTML content into editor
      loadEditorContent(editor, htmlContent)
    }

    setEditorMode(newMode)

    // Save preference to localStorage
    try {
      localStorage.setItem('e2_editor_mode', newMode)
    } catch (e) {
      // localStorage may not be available
    }
  }, [editor, editorMode, htmlContent])

  // Get current bio content for submission
  const getCurrentContent = useCallback(() => {
    if (editorMode === 'html') {
      return htmlContent
    }
    if (editor) {
      const html = editor.getHTML()
      const withEntities = convertRawBracketsToEntities(html)
      return convertToE2Syntax(withEntities)
    }
    return ''
  }, [editor, editorMode, htmlContent])

  // Handle bookmark removal
  const handleRemoveBookmark = useCallback((nodeId) => {
    setBookmarks(prev => prev.filter(b => b.node_id !== nodeId))
    setRemovedBookmarks(prev => new Set([...prev, nodeId]))
  }, [])

  // Handle drag end for bookmark reordering
  const handleBookmarkDragEnd = useCallback((event) => {
    const { active, over } = event

    if (active.id !== over.id) {
      setBookmarks((items) => {
        const oldIndex = items.findIndex((item) => item.node_id === active.id)
        const newIndex = items.findIndex((item) => item.node_id === over.id)
        return arrayMove(items, oldIndex, newIndex)
      })
    }
  }, [])

  // Handle file selection for image upload. The server identifies the real format from the
  // file's contents and resizes everything, so this is just quick feedback: an image type (or a
  // HEIC/HEIF file, which some browsers report with no type) under the upload limit.
  const handleFileSelect = useCallback((e) => {
    const file = e.target.files[0]
    if (file) {
      if (!isAcceptedImageFile(file)) {
        setUploadStatus({ type: 'error', message: 'Only JPEG, PNG, GIF, WebP and HEIC images are allowed' })
        setSelectedFile(null)
        return
      }
      if (file.size > MAX_UPLOAD_BYTES) {
        setUploadStatus({ type: 'error', message: `Image is too large. Maximum size is ${MAX_UPLOAD_BYTES / (1024 * 1024)}MB` })
        setSelectedFile(null)
        return
      }
      setSelectedFile(file)
      setUploadStatus(null)
    }
  }, [])

  // Handle image upload
  const handleImageUpload = useCallback(async () => {
    if (!selectedFile) return

    setUploading(true)
    setUploadStatus(null)

    try {
      const formData = new FormData()
      formData.append('imgsrc_file', selectedFile)

      // If admin is uploading for another user, pass target_user_id
      let uploadUrl = '/api/user/upload-image'
      const targetUser = data?.user
      const currentViewer = data?.viewer
      const editingOwnProfile = targetUser && currentViewer &&
        String(currentViewer.node_id) === String(targetUser.node_id)
      if (!editingOwnProfile && currentViewer?.is_admin && targetUser) {
        uploadUrl += `?target_user_id=${targetUser.node_id}`
      }

      const response = await fetch(uploadUrl, {
        method: 'POST',
        credentials: 'same-origin',
        body: formData
      })

      const result = await response.json()

      if (result.success) {
        setUploadStatus({ type: 'success', message: result.message })
        setSelectedFile(null)
        // A new image can have the address of the old one, which the browser would show again
        setNewImage({ imgsrc: 1, imgsrc_url: `${result.imgsrc_url}?new=${Date.now()}` })
        setRemoveImage(false)
      } else {
        setUploadStatus({ type: 'error', message: result.error || 'Upload failed' })
      }
    } catch (err) {
      setUploadStatus({ type: 'error', message: err.message || 'An error occurred during upload' })
    } finally {
      setUploading(false)
    }
  }, [selectedFile, data])

  // Save the profile. currentPassword is only passed (from the modal) for password/email changes.
  const saveProfile = useCallback(async (currentPassword) => {
    setSaving(true)
    setError(null)
    setSuccess(null)

    try {
      // Get current bio content from editor using shared hook
      const bioContent = getCurrentContent()

      // Build JSON data for submission
      const submitData = {
        node_id: user.node_id,
        ...formData,
        user_doctext: bioContent
      }

      if (currentPassword) {
        submitData.current_password = currentPassword
      }

      // Add image removal flag
      if (removeImage) {
        submitData.remove_image = true
      }

      // Add bookmarks to remove
      if (removedBookmarks.size > 0) {
        submitData.bookmark_remove = Array.from(removedBookmarks)
      }

      // Add bookmark order (array of node_ids in desired order)
      const originalBookmarkIds = (data.user.bookmarks || []).map(b => b.node_id)
      const currentBookmarkIds = bookmarks.map(b => b.node_id)
      if (JSON.stringify(originalBookmarkIds) !== JSON.stringify(currentBookmarkIds)) {
        submitData.bookmark_order = currentBookmarkIds
      }

      // Submit via API
      const response = await fetch('/api/user/edit', {
        method: 'POST',
        credentials: 'same-origin',
        headers: {
          'Content-Type': 'application/json'
        },
        body: JSON.stringify(submitData)
      })

      const result = await response.json()

      // A wrong (or missing) current password: keep the modal open and say so there.
      if (!result.success && currentPassword && /^current_password_/.test(result.code || '')) {
        setPasswordModalError(result.error || 'Your current password is incorrect.')
        return
      }
      setPasswordModalOpen(false)

      if (result.success) {
        // A new address waits for confirmation: the account keeps its current one until then
        const keptEmail = result.email_pending ? savedEmail : formData.email
        if (result.email_pending) {
          setPendingEmail(result.email_pending.email)
        } else if (formData.email !== savedEmail) {
          setPendingEmail('')
        }
        setSuccess(result.email_pending
          ? `Profile updated. We sent a link to ${result.email_pending.email} to confirm the new address.`
          : 'Profile updated successfully!')
        setRemovedBookmarks(new Set())
        // Update the saved bookmark order baseline so dirty detection uses the new order
        setSavedBookmarkOrder(bookmarks.map(b => b.node_id))
        // Everything just saved is the new baseline; clear the one-shot fields.
        setSavedProfile({
          realname: formData.realname,
          email: keptEmail,
          mission: formData.mission,
          specialties: formData.specialties,
          employment: formData.employment,
          motto: formData.motto
        })
        setFormData(prev => ({ ...prev, passwd: '', email: keptEmail }))
        setConfirmPasswd('')
        if (removeImage) setNewImage({ imgsrc: '', imgsrc_url: '' })
        setRemoveImage(false)
        setBioModified(false)
        setIsDirty(false)
      } else {
        setError(result.error || 'Failed to update profile')
      }
    } catch (err) {
      setPasswordModalOpen(false)
      setError(err.message || 'An error occurred while saving')
    } finally {
      setSaving(false)
    }
  }, [formData, savedEmail, removeImage, removedBookmarks, bookmarks, user.node_id, getCurrentContent, data.user.bookmarks])

  // Password and email changes are confirmed with the current password in a modal first.
  const handleSubmit = useCallback((e) => {
    e.preventDefault()
    if (needsCurrentPassword) {
      setPasswordModalError(null)
      setPasswordModalOpen(true)
      return
    }
    saveProfile(null)
  }, [needsCurrentPassword, saveProfile])

  // Handle tab navigation - navigates to Settings page with hash
  const handleTabChange = useCallback((tab) => {
    if (tab === 'profile') {
      // Already on profile edit, do nothing
      return
    }
    // Navigate to Settings page with the selected tab
    window.location.href = `/node/superdoc/Settings#${tab}`
  }, [])

  return (
    <div className="user-edit">
      <h2 className="user-edit-title">Settings</h2>

      {/* Save button and status - matches Settings layout */}
      <div className="user-edit-save-bar">
        <button
          type="submit"
          form="profile-form"
          disabled={saving || (hasPasswordInput && !passwordsMatch)}
          className="user-edit-save-btn"
        >
          {saving ? 'Saving...' : 'Save Changes'}
        </button>

        {hasPasswordInput && !passwordsMatch && (
          <span className="user-edit-status user-edit-status--error">
            Passwords must match to save
          </span>
        )}

        {success && (
          <span className="user-edit-status user-edit-status--success">
            ✓ {success}
          </span>
        )}

        {error && (
          <span className="user-edit-status user-edit-status--error">
            Error: {error}
          </span>
        )}

        {isDirty && !saving && !success && (
          <span className="user-edit-status user-edit-status--dirty">
            You have unsaved changes
          </span>
        )}
      </div>

      {/* Tab-style navigation - shared component */}
      {/* Only show full navigation when editing own profile, otherwise just show profile edit header */}
      {isOwnProfile ? (
        <SettingsNavigation
          activeTab="profile"
          onTabChange={handleTabChange}
          username={user.title}
          showAdminTab={Boolean(viewer?.is_editor)}
        />
      ) : (
        <div className="user-edit-admin-header">
          <span className="user-edit-admin-label">
            Editing profile for: {user.title}
          </span>
        </div>
      )}

      <form id="profile-form" onSubmit={handleSubmit}>
        {/* Account Settings Section */}
        <h2 className="user-edit-section-title">
          Account Settings
        </h2>

        <fieldset className="user-edit-fieldset">
          <legend className="user-edit-legend">Credentials</legend>

          {/* Real name */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              Real Name
            </label>
            <input
              type="text"
              name="realname"
              value={formData.realname}
              onChange={handleInputChange}
              maxLength={MAX_REALNAME_LENGTH}
              className="user-edit-input user-edit-input--medium"
            />
            {(savedProfile ? savedProfile.realname : user.realname) && (
              <div className="user-edit-hint">
                Currently: {savedProfile ? savedProfile.realname : user.realname}
              </div>
            )}
          </div>

          {/* Password */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              Change Password
            </label>
            <div className="user-edit-password-row">
              <input
                type="password"
                name="passwd"
                value={formData.passwd}
                onChange={handleInputChange}
                placeholder="Leave blank to keep current"
                className={`user-edit-input user-edit-input--medium${hasPasswordInput ? (passwordsMatch ? ' user-edit-input--valid' : ' user-edit-input--invalid') : ''}`}
              />
              {hasPasswordInput && (
                <span className={`user-edit-password-icon${passwordsMatch ? ' user-edit-password-icon--valid' : ' user-edit-password-icon--invalid'}`}>
                  {passwordsMatch ? '✓' : '✗'}
                </span>
              )}
            </div>
          </div>

          {/* Confirm Password */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              Confirm Password
            </label>
            <div className="user-edit-password-row">
              <input
                type="password"
                value={confirmPasswd}
                onChange={(e) => setConfirmPasswd(e.target.value)}
                placeholder="Re-enter new password"
                className={`user-edit-input user-edit-input--medium${hasPasswordInput ? (passwordsMatch ? ' user-edit-input--valid' : ' user-edit-input--invalid') : ''}`}
              />
              {hasPasswordInput && (
                <span className={`user-edit-password-icon${passwordsMatch ? ' user-edit-password-icon--valid' : ' user-edit-password-icon--invalid'}`}>
                  {passwordsMatch ? '✓' : '✗'}
                </span>
              )}
            </div>
            {hasPasswordInput && !passwordsMatch && (
              <div className="user-edit-error-hint">
                Passwords do not match
              </div>
            )}
          </div>

          {/* Email */}
          <div>
            <label className="user-edit-label">
              Email Address
            </label>
            <input
              type="email"
              name="email"
              value={formData.email}
              onChange={handleInputChange}
              maxLength={MAX_EMAIL_LENGTH}
              className="user-edit-input user-edit-input--medium"
            />
            {(savedProfile ? savedProfile.email : user.email) && (
              <div className="user-edit-hint">
                Currently: {savedProfile ? savedProfile.email : user.email}
              </div>
            )}
            <PendingEmailNotice email={pendingEmail} onCancelled={() => setPendingEmail('')} />
          </div>
        </fieldset>

        {/* User image section - show if user has image or can upload */}
        {(user.imgsrc || can_have_image) ? (
          <fieldset className="user-edit-fieldset">
            <legend className="user-edit-legend">Profile Image</legend>

            {/* Show current image if exists */}
            {user.imgsrc && (
              <div className="user-edit-image-current">
                <img
                  src={user.imgsrc_url}
                  alt={`${user.title}'s image`}
                  className="user-edit-image-preview"
                />
                <label className="user-edit-image-remove-label">
                  <input
                    type="checkbox"
                    checked={removeImage}
                    onChange={(e) => setRemoveImage(e.target.checked)}
                  />
                  <strong>Remove image</strong>
                </label>
              </div>
            )}

            {/* Upload new image section */}
            {!!can_have_image && (
              <div className={user.imgsrc ? 'user-edit-image-upload user-edit-image-upload--has-current' : 'user-edit-image-upload'}>
                <p className="user-edit-hint">
                  {!isOwnProfile && viewer?.is_admin ? (
                    <>Upload an image for <strong>{user.title}</strong>. Admin uploads skip moderator review.</>
                  ) : (
                    <>Upload a new image: JPEG, PNG, GIF, WebP or HEIC, up to {MAX_UPLOAD_BYTES / (1024 * 1024)}MB.
                    It will be resized to fit automatically.</>
                  )}
                </p>

                <div className="user-edit-image-upload-row">
                  <input
                    type="file"
                    accept={IMAGE_ACCEPT}
                    onChange={handleFileSelect}
                    className="user-edit-file-input"
                  />

                  {selectedFile && (
                    <button
                      type="button"
                      onClick={handleImageUpload}
                      disabled={uploading}
                      className="user-edit-upload-btn"
                    >
                      {uploading ? 'Uploading...' : 'Upload Image'}
                    </button>
                  )}
                </div>

                {selectedFile && (
                  <div className="user-edit-hint">
                    Selected: {selectedFile.name} ({Math.round(selectedFile.size / 1024)}KB)
                  </div>
                )}

                {uploadStatus && (
                  <div className={`user-edit-upload-status${uploadStatus.type === 'error' ? ' user-edit-upload-status--error' : ' user-edit-upload-status--success'}`}>
                    {uploadStatus.type === 'success' ? '✓ ' : ''}{uploadStatus.message}
                  </div>
                )}
              </div>
            )}

            {/* Show message for users who can't upload */}
            {!can_have_image && !user.imgsrc && (
              <p className="user-edit-hint user-edit-hint--italic">
                You must reach level 1 to upload a homenode image.
              </p>
            )}
          </fieldset>
        ) : null}

        {/* Profile Information Section */}
        <h2 className="user-edit-section-title user-edit-section-title--spaced">
          Profile Information
        </h2>

        <fieldset className="user-edit-fieldset">
          <legend className="user-edit-legend">About You</legend>

          {/* Mission drive */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              Mission drive within everything
            </label>
            <input
              type="text"
              name="mission"
              value={formData.mission}
              onChange={handleInputChange}
              className="user-edit-input user-edit-input--full"
            />
          </div>

          {/* Specialties */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              Specialties
            </label>
            <input
              type="text"
              name="specialties"
              value={formData.specialties}
              onChange={handleInputChange}
              className="user-edit-input user-edit-input--full"
            />
          </div>

          {/* School/Company */}
          <div className="user-edit-field">
            <label className="user-edit-label">
              School/Company
            </label>
            <input
              type="text"
              name="employment"
              value={formData.employment}
              onChange={handleInputChange}
              className="user-edit-input user-edit-input--full"
            />
          </div>

          {/* Motto */}
          <div>
            <label className="user-edit-label">
              Motto
            </label>
            <input
              type="text"
              name="motto"
              value={formData.motto}
              onChange={handleInputChange}
              className="user-edit-input user-edit-input--full"
            />
          </div>
        </fieldset>

        {/* User bio with TipTap editor */}
        <h2 className="user-edit-section-title user-edit-section-title--spaced">
          Bio
        </h2>

        <fieldset className="user-edit-fieldset">
          <legend className="user-edit-legend">Your Bio</legend>
          <p className="user-edit-hint">
            Write about yourself. This will appear on your homenode for other users to see.
          </p>

          {/* Rich/HTML mode toggle - using shared component */}
          <div className="user-edit-editor-toggle">
            <EditorModeToggle mode={editorMode} onToggle={toggleMode} />
          </div>

          {/* Editor */}
          {editorMode === 'rich' ? (
            <div className="e2-editor-container user-edit-editor-container">
              <MenuBar editor={editor} />
              <EditorContent
                editor={editor}
                className="e2-editor-content user-edit-editor-content"
              />
            </div>
          ) : (
            <textarea
              value={htmlContent}
              onChange={onHtmlChange}
              rows={15}
              className="user-edit-html-textarea"
            />
          )}

          {/* Live Preview */}
          <div className="user-edit-preview">
            <p className="user-edit-preview-label">
              <strong>Preview:</strong>
            </p>
            <PreviewContent
              editor={editor}
              editorMode={editorMode}
              htmlContent={htmlContent}
              previewTrigger={previewTrigger}
            />
          </div>
        </fieldset>

        {/* Bookmarks section - below bio */}
        {bookmarks.length > 0 && (
          <>
            <h2 className="user-edit-section-title user-edit-section-title--spaced">
              Bookmarks
            </h2>

            <fieldset className="user-edit-fieldset">
              <legend className="user-edit-legend">Manage Bookmarks</legend>
              <p className="user-edit-hint">
                Drag to reorder your bookmarks, or click × to remove. Changes are saved when you click "Save Changes".
              </p>

              <DndContext
                sensors={sensors}
                collisionDetection={closestCenter}
                onDragEnd={handleBookmarkDragEnd}
              >
                <SortableContext
                  items={bookmarks.map(b => b.node_id)}
                  strategy={verticalListSortingStrategy}
                >
                  <div className="user-edit-bookmarks-list">
                    {bookmarks.map((bookmark) => (
                      <SortableBookmarkItem
                        key={bookmark.node_id}
                        id={bookmark.node_id}
                        title={bookmark.title}
                        onRemove={handleRemoveBookmark}
                      />
                    ))}
                  </div>
                </SortableContext>
              </DndContext>

              {bookmarks.length === 0 && (
                <p className="user-edit-hint user-edit-hint--italic">
                  No bookmarks remaining.
                </p>
              )}
            </fieldset>
          </>
        )}
      </form>

      <CurrentPasswordModal
        isOpen={passwordModalOpen}
        onClose={() => setPasswordModalOpen(false)}
        onConfirm={saveProfile}
        changing={describeCredentialChange(passwordChanging, emailChanging)}
        isSubmitting={saving}
        error={passwordModalError}
      />
    </div>
  )
}

export default UserEdit
