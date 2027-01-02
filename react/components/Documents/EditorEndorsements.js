import React, { useState, useEffect } from 'react';
import LinkNode from '../LinkNode';
import { urlParams, pushParams, onUrlChange } from '../../utils/urlParams';
import { usePageData } from '../../hooks/usePageData';
import Loading from '../Loading';

/**
 * Editor Endorsements - Shows nodes endorsed (cooled) by editors.
 * Styles in CSS: .editor-endorsements__*
 *
 * Fully client-resolved (#4528): the Page is a pure gate. This fetches GET /api/editor_endorsements
 * (which lists the editors + the selected editor's endorsements) on mount, and the picker refetches
 * IN PLACE -- no full page reload. The URL is kept in sync via history.pushState so a selected
 * editor is shareable and back/forward work (popstate refetches).
 */
const editorFromUrl = () => urlParams().text('editor').replace(/[^\d]/g, '');

const EditorEndorsements = () => {
  // The one picked in the form, and the one whose endorsements are asked for
  const [selectedEditorId, setSelectedEditorId] = useState(editorFromUrl);
  const [shown, setShown] = useState(editorFromUrl);
  const { data, error } = usePageData('/api/editor_endorsements', { editor: shown });

  useEffect(() => onUrlChange(() => {
    const id = editorFromUrl();
    setSelectedEditorId(id);
    setShown(id);
  }), []);

  const handleSubmit = (e) => {
    e.preventDefault();
    if (selectedEditorId) {
      pushParams({ editor: selectedEditorId });
      setShown(selectedEditorId);
    }
  };

  if (error) {
    return <div className="editor-endorsements"><p className="error-message" role="alert">{error}</p></div>;
  }

  if (!data) {
    return <div className="editor-endorsements"><Loading /></div>;
  }

  const { editors = [], selected_editor, endorsements = [] } = data;

  return (
    <div className="editor-endorsements">
      {/* Editor Selection Form */}
      <div className="editor-endorsements__form-section">
        <form onSubmit={handleSubmit} className="editor-endorsements__form">
          <label className="editor-endorsements__label">
            Select your <strong>favorite</strong> editor to see what they've{' '}
            <LinkNode type="superdoc" title="Page of Cool" display="endorsed" />:
          </label>
          <div className="editor-endorsements__form-row">
            <select
              name="editor"
              value={selectedEditorId}
              onChange={(e) => setSelectedEditorId(e.target.value)}
              className="editor-endorsements__select"
            >
              <option value="">-- Choose an editor --</option>
              {editors.map((editor) => (
                <option key={editor.node_id} value={editor.node_id}>
                  {editor.title}
                </option>
              ))}
            </select>
            <button
              type="submit"
              disabled={!selectedEditorId}
              className={`editor-endorsements__button ${!selectedEditorId ? 'editor-endorsements__button--disabled' : ''}`}
            >
              Show Endorsements
            </button>
          </div>
        </form>
      </div>

      {/* Endorsements Results */}
      {selected_editor && (
        <div className="editor-endorsements__results">
          <h2 className="editor-endorsements__results-title">
            <LinkNode type="user" title={selected_editor.title} /> has endorsed{' '}
            {endorsements.length} node{endorsements.length !== 1 ? 's' : ''}
          </h2>

          {endorsements.length > 0 ? (
            <ul className="editor-endorsements__list">
              {endorsements.map((endorsement) => (
                <li key={endorsement.node_id} className="editor-endorsements__list-item">
                  <LinkNode type={endorsement.type} title={endorsement.title} />
                  {endorsement.type === 'e2node' && endorsement.writeup_count !== undefined && (
                    <span className="editor-endorsements__meta">
                      {' '}
                      - {endorsement.writeup_count} writeup
                      {endorsement.writeup_count === 0 || endorsement.writeup_count > 1 ? 's' : ''}
                    </span>
                  )}
                  {endorsement.type !== 'e2node' && (
                    <span className="editor-endorsements__meta"> - ({endorsement.type})</span>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <p className="editor-endorsements__empty">No endorsements found for this editor.</p>
          )}
        </div>
      )}
    </div>
  );
};

export default EditorEndorsements;
