import React from 'react'

/**
 * PreviewBox - the box a preview is shown in. Takes HTML that is already sanitized
 * (renderE2Content), or null to say there is nothing to preview yet.
 */
const PreviewBox = ({ html }) => {
  if (html === null) {
    return (
      <div style={{
        padding: '20px',
        backgroundColor: 'var(--e2-bg-body, #fff)',
        border: '1px solid var(--e2-border-color-light, #e0e0e0)',
        borderRadius: '4px',
        color: 'var(--e2-color-muted, #666)',
        fontStyle: 'italic',
        textAlign: 'center'
      }}>
        Start typing to see preview...
      </div>
    )
  }

  return (
    <div
      className="content"
      style={{
        padding: '12px',
        backgroundColor: 'var(--e2-bg-body, #fff)',
        border: '1px solid var(--e2-border-color-light, #e0e0e0)',
        borderRadius: '4px',
        lineHeight: '1.6'
      }}
      dangerouslySetInnerHTML={{ __html: html }}
    />
  )
}

export default PreviewBox
