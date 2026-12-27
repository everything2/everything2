import React, { useMemo } from 'react'
import WriteupEditorHeader from './WriteupEditorHeader'
import MenuBarPlaceholder from './Editor/MenuBarPlaceholder'
import PreviewBox from './Editor/PreviewBox'
import { renderE2Content, normalizeEditorHtml } from './Editor/E2HtmlSanitizer'
import { storedEditorMode } from '../utils/editorMode'
import { parseDraftTitle } from '../utils/publishDefaults'
import { decodeHtmlEntities } from '../utils/textUtils'

/**
 * WriteupEditorPlaceholder - stands where InlineWriteupEditor will be while it is downloaded, and
 * says so if that fails.
 *
 * It takes the editor's props and is laid out like it, text included, so the page doesn't jump
 * when the editor arrives and the member can read what they're about to edit. Nothing in it takes
 * input, so nothing typed can be lost in the change.
 *
 * It is part of the main bundle: never import anything here that uses TipTap.
 *
 * onRetry: given when the download failed; tries it again.
 */
const WriteupEditorPlaceholder = ({ onRetry, initialContent, ...editorProps }) => {
  const { e2nodeId, writeupId, draftId, draftAuthor } = editorProps
  const e2nodeTitle = e2nodeId ? editorProps.e2nodeTitle : parseDraftTitle(editorProps.e2nodeTitle).e2nodeTitle
  const htmlMode = storedEditorMode() === 'html'
  const text = useMemo(() => normalizeEditorHtml(initialContent || ''), [initialContent])
  // An empty rich editor holds an empty paragraph
  const html = useMemo(() => renderE2Content(text || '<p></p>').html, [text])

  return (
    <div className="inline-editor inline-editor-loading" aria-busy={!onRetry}>
      <WriteupEditorHeader {...editorProps} e2nodeTitle={e2nodeTitle}>
        <div className="inline-editor-loading__toggle" />
      </WriteupEditorHeader>

      {onRetry && (
        <div className="inline-editor-error inline-editor-loading__error" role="alert">
          <span>The editor couldn&apos;t be loaded. Check your connection and try again.</span>
          <button type="button" onClick={onRetry} className="inline-editor-btn inline-editor-btn--save">
            Try again
          </button>
        </div>
      )}

      {htmlMode ? (
        <textarea className="inline-editor-textarea" aria-label="Writeup content (HTML)" value={text} readOnly disabled />
      ) : (
        <div className="inline-editor-content">
          <div className="inline-editor-loading__controls" aria-hidden="true">
            <MenuBarPlaceholder />
          </div>
          <div className="inline-editor-loading__text" dangerouslySetInnerHTML={{ __html: html }} />
        </div>
      )}

      <div className="inline-editor-footer">
        <div className="inline-editor-footer-row">
          <div className="inline-editor-status" role="status">{onRetry ? '' : 'Loading the editor...'}</div>
          <div className="inline-editor-actions inline-editor-loading__controls" aria-hidden="true">
            {!writeupId && draftId && !draftAuthor && (
              <button type="button" className="inline-editor-btn inline-editor-btn--delete" disabled>Delete Draft</button>
            )}
            {writeupId ? (
              <>
                <select className="inline-editor-select" disabled><option>Loading...</option></select>
                <button type="button" className="inline-editor-btn inline-editor-btn--primary" disabled>Update</button>
              </>
            ) : (
              <button type="button" className="inline-editor-btn inline-editor-btn--save" disabled>Save</button>
            )}
          </div>
        </div>

        {!writeupId && !draftAuthor && (
          <div className="inline-editor-publish-row inline-editor-loading__controls" aria-hidden="true">
            <span className="inline-editor-publish-label">
              Publishing: <strong className="inline-editor-publish-title">{decodeHtmlEntities(e2nodeTitle)}</strong>
              {editorProps.e2nodeId && (
                <span className="inline-editor-status-indicator inline-editor-status-indicator--found">✓</span>
              )}
            </span>
            <span className="inline-editor-publish-label">as</span>
            <select className="inline-editor-select" disabled><option>Loading...</option></select>
            <label className="inline-editor-checkbox-label"><input type="checkbox" disabled />Hide from New Writeups</label>
            <button type="button" className="inline-editor-btn inline-editor-btn--primary" disabled>Publish</button>
          </div>
        )}
      </div>

      <div className="inline-editor-preview-section" aria-hidden="true">
        <div className="inline-editor-preview-header">
          <h4 className="inline-editor-preview-title">Preview</h4>
          <button type="button" className="inline-editor-preview-toggle inline-editor-loading__controls" disabled>Hide</button>
        </div>
        <PreviewBox html={text ? html : null} />
      </div>
    </div>
  )
}

export default WriteupEditorPlaceholder
