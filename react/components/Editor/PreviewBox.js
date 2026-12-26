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
        backgroundColor: '#fff',
        border: '1px solid #e0e0e0',
        borderRadius: '4px',
        color: '#999',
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
        backgroundColor: '#fff',
        border: '1px solid #e0e0e0',
        borderRadius: '4px',
        lineHeight: '1.6'
      }}
      dangerouslySetInnerHTML={{ __html: html }}
    />
  )
}

export default PreviewBox
