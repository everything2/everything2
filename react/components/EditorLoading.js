import React from 'react'

/**
 * EditorLoading - shown in place of the document and usergroup description editors while they are
 * downloaded (see utils/lazyEditor), and says so if that fails.
 */
const EditorLoading = ({ onRetry, onCancel }) => (
  <div className="editor-loading" aria-busy={!onRetry}>
    {onRetry ? (
      <p role="alert">The editor couldn&apos;t be loaded. Check your connection and try again.</p>
    ) : (
      <p role="status">Loading the editor...</p>
    )}
    <div className="editor-loading__actions">
      <button type="button" onClick={onCancel} className="usergroup-description-editor__cancel-btn">Cancel</button>
      {onRetry && (
        <button type="button" onClick={onRetry} className="usergroup-description-editor__save-btn">Try again</button>
      )}
    </div>
  </div>
)

export default EditorLoading
