import React from 'react'
import { decodeHtmlEntities } from '../utils/textUtils'

/**
 * The heading of the inline writeup editor, saying what is being written. The editor's loading
 * placeholder uses it too, so the heading is right from the first moment.
 *
 * children: what goes on the right (the Rich/HTML switch).
 */
const WriteupEditorHeader = ({ e2nodeTitle, draftId, writeupId, writeupAuthor, isOwnWriteup, draftAuthor, children }) => (
  <div className="inline-editor-header">
    <div>
      <h3 className="inline-editor-title">
        {writeupId
          ? (isOwnWriteup ? 'Editing your writeup' : `Editing ${writeupAuthor}'s writeup`)
          : draftAuthor
            ? `Editing ${draftAuthor}'s draft`
            : (draftId ? 'Continue your draft' : 'Add a Writeup')}
      </h3>
      {!writeupId && (
        <span className="inline-editor-subtitle">
          to "{decodeHtmlEntities(e2nodeTitle)}"
        </span>
      )}
    </div>
    {children}
  </div>
)

export default WriteupEditorHeader
