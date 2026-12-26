import React, { useState } from 'react'
import { useEditor, EditorContent } from '@tiptap/react'
import { getE2EditorExtensions } from './Editor/useE2Editor'
import { convertToE2Syntax } from './Editor/E2LinkExtension'
import { convertRawBracketsToEntities } from './Editor/RawBracketExtension'
import MenuBar from './Editor/MenuBar'
import EditorModeToggle from './Editor/EditorModeToggle'
import PreviewContent from './Editor/PreviewContent'
import './Editor/E2Editor.css'
import { loadEditorContent, prepareEditorContent } from './Editor/setEditorContent'
import { storedEditorMode } from '../utils/editorMode'

/**
 * DocumentEditor - Tiptap-based editor for documents. Document.js shows it with lazyEditor, so
 * only people who edit a document download it.
 *
 * onSave: called with the text to store
 */
const DocumentEditor = ({ title, initialContent, onSave, onCancel, saveStatus, errorMessage }) => {
  const [editorMode, setEditorMode] = useState(storedEditorMode)
  const [htmlContent, setHtmlContent] = useState(initialContent)
  const [previewTrigger, setPreviewTrigger] = useState(0)

  // Initialize Tiptap editor
  const editor = useEditor({
    extensions: getE2EditorExtensions(),
    content: prepareEditorContent(initialContent),
    onUpdate: ({ editor }) => {
      // Keep htmlContent in sync for HTML mode switching
      const html = convertToE2Syntax(editor.getHTML())
      setHtmlContent(convertRawBracketsToEntities(html))
      // Trigger preview update
      setPreviewTrigger(prev => prev + 1)
    },
  })

  const handleSave = () => {
    let content = htmlContent
    if (editorMode === 'rich' && editor) {
      content = convertRawBracketsToEntities(convertToE2Syntax(editor.getHTML()))
    }
    onSave(content)
  }

  // Handle mode toggle
  const handleModeToggle = () => {
    const newMode = editorMode === 'rich' ? 'html' : 'rich'

    if (newMode === 'html' && editor) {
      // Switching to HTML mode - get content from Tiptap
      const html = convertToE2Syntax(editor.getHTML())
      setHtmlContent(convertRawBracketsToEntities(html))
    } else if (newMode === 'rich' && editor) {
      // Switching to Rich mode - update Tiptap with HTML content
      loadEditorContent(editor, htmlContent)
    }

    setEditorMode(newMode)

    // Save preference to localStorage
    try {
      localStorage.setItem('e2_editor_mode', newMode)
    } catch (e) {
      // Ignore localStorage errors
    }

    // Save preference to server
    fetch('/api/preferences/set', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      credentials: 'include',
      body: JSON.stringify({ tiptap_editor_raw: newMode === 'html' ? 1 : 0 })
    }).catch(err => console.error('Failed to save editor mode preference:', err))
  }

  return (
    <div className="document-editor e2-editor document-editor__container">
      {/* Header with title and mode toggle */}
      <div className="document-editor__header">
        <h3 className="document-editor__title">Editing: {title}</h3>
        <EditorModeToggle
          mode={editorMode}
          onToggle={handleModeToggle}
          disabled={false}
        />
      </div>

      {/* Error message */}
      {errorMessage && (
        <div className="document-editor__error-box">
          Error: {errorMessage}
        </div>
      )}

      {/* Editor */}
      {editorMode === 'rich' ? (
        <div className="document-editor__editor-container">
          <MenuBar editor={editor} />
          <div className="e2-editor-wrapper e2-editor-wrapper--padded">
            <EditorContent editor={editor} />
          </div>
        </div>
      ) : (
        <textarea
          value={htmlContent}
          onChange={(e) => {
            setHtmlContent(e.target.value)
            setPreviewTrigger(prev => prev + 1)
          }}
          className="document-editor__textarea"
          spellCheck={false}
        />
      )}

      {/* Action buttons */}
      <div className="document-editor__action-row">
        <button
          onClick={onCancel}
          disabled={saveStatus === 'saving'}
          className="document-editor__cancel-button"
        >
          Cancel
        </button>
        <button
          onClick={handleSave}
          disabled={saveStatus === 'saving'}
          className={`document-editor__save-button${saveStatus === 'saving' ? ' document-editor__button--disabled' : ''}`}
        >
          {saveStatus === 'saving' ? 'Saving...' : 'Save'}
        </button>
      </div>

      {/* Preview Section */}
      <div className="document-editor__preview-section">
        <h4 className="document-editor__preview-title">Preview</h4>
        <PreviewContent
          editor={editor}
          editorMode={editorMode}
          htmlContent={htmlContent}
          previewTrigger={previewTrigger}
        />
      </div>
    </div>
  )
}

export default DocumentEditor
