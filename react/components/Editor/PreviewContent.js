import React, { useMemo } from 'react';
import { convertToE2Syntax } from './E2LinkExtension';
import { convertRawBracketsToEntities } from './RawBracketExtension';
import { renderE2Content } from './E2HtmlSanitizer';
import PreviewBox from './PreviewBox';

/**
 * PreviewContent - Renders live preview of editor content
 *
 * Shared component used by both EditorBeta and InlineWriteupEditor.
 * Updates reactively via previewTrigger when editor content changes.
 *
 * Props:
 * - editor: TipTap editor instance
 * - editorMode: 'rich' or 'html'
 * - htmlContent: Raw HTML content (used when editorMode is 'html')
 * - previewTrigger: Counter that forces re-computation when content changes
 */
const PreviewContent = ({ editor, editorMode, htmlContent, previewTrigger }) => {
  // Get current content from editor or HTML textarea
  // previewTrigger forces re-computation when editor content changes
  const currentContent = useMemo(() => {
    if (editorMode === 'html') {
      return htmlContent;
    }
    // useEditor() can briefly hand a render the editor it just destroyed; TipTap v3's
    // destroy() nulls the schema, so getHTML() on it would throw.
    if (editor && !editor.isDestroyed) {
      if (editor.isEmpty) return ''; // its HTML would be an empty paragraph
      const html = editor.getHTML();
      const withEntities = convertRawBracketsToEntities(html);
      return convertToE2Syntax(withEntities);
    }
    return '';
    // eslint-disable-next-line react-hooks/exhaustive-deps -- previewTrigger says the editor's content changed
  }, [editor, editorMode, htmlContent, previewTrigger]);

  // Render through E2 sanitizer with link parsing
  const renderedContent = useMemo(() => {
    if (!currentContent) return '';
    const { html } = renderE2Content(currentContent);
    return html;
  }, [currentContent]);

  return <PreviewBox html={currentContent ? renderedContent : null} />;
};

export default PreviewContent;
