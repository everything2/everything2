import { useEffect } from 'react'
import WriteupEditorPlaceholder from './WriteupEditorPlaceholder'
import { lazyEditor } from '../utils/lazyEditor'

/**
 * LazyWriteupEditor - InlineWriteupEditor, downloaded when someone needs it (#4608)
 *
 * The editor and TipTap would nearly double the main bundle, and guests never write, so they are
 * kept out of it. Use this component, with the editor's own props, wherever the editor is shown;
 * importing InlineWriteupEditor itself from the main bundle puts all of it back
 * (mainBundle.test.js checks). Don't add webpackPrefetch here: it would send the editor to guests.
 */
const { LazyEditor, loadEditor } = lazyEditor({
  load: () => import(
    /* webpackChunkName: "writeup-editor", webpackFetchPriority: "high" */ './InlineWriteupEditor'
  ),
  Placeholder: WriteupEditorPlaceholder,
  action: 'loading the writeup editor'
})

export const loadWriteupEditor = loadEditor

/**
 * Put this next to an Edit button: it starts the download once the page is up, so the editor is
 * there by the time the button is clicked.
 */
export const PreloadWriteupEditor = () => {
  useEffect(() => {
    // If it fails, the click tries again and says so
    loadWriteupEditor().catch(() => {})
  }, [])
  return null
}

export default LazyEditor
