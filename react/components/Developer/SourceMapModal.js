import React from 'react'
import Modal from '../Modal'
import SourceMapDisplay from './SourceMapDisplay'

/**
 * SourceMapModal - Modal wrapper for SourceMapDisplay
 *
 * Displays the source map in a modal dialog, reusing the
 * SourceMapDisplay component for consistent rendering.
 */
const SourceMapModal = ({ isOpen, onClose, sourceMap, nodeTitle }) => {
  return (
    <Modal
      isOpen={isOpen}
      onClose={onClose}
      label="Source Map"
      className="modal-compact modal-compact--wide"
    >
      <div className="modal-compact__content">
        <SourceMapDisplay
          sourceMap={sourceMap}
          title={`Source Map: ${nodeTitle}`}
          showContributeBox={true}
          showDescription={true}
          showEmptyState={true}
        />

        <div className="modal-compact__btn-row mt-4">
          <button
            type="button"
            onClick={onClose}
            className="modal-compact__btn modal-compact__btn--secondary modal-compact__btn--inline"
          >
            Close
          </button>
        </div>
      </div>
    </Modal>
  )
}

export default SourceMapModal
