import React, { Suspense, lazy, useEffect, useState } from 'react'
import WriteupEditorPlaceholder from './WriteupEditorPlaceholder'
import { reportClientError } from '../utils/reportClientError'

/**
 * LazyWriteupEditor - InlineWriteupEditor, downloaded when someone needs it (#4608)
 *
 * The editor and TipTap would nearly double the main bundle, and guests never write, so they are
 * kept out of it. Use this component, with the editor's own props, wherever the editor is shown;
 * importing InlineWriteupEditor itself from the main bundle puts all of it back
 * (mainBundle.test.js checks). Don't add webpackPrefetch here: it would send the editor to guests.
 */
let loadedEditor = null

export const loadWriteupEditor = async () => {
  loadedEditor = await import(
    /* webpackChunkName: "writeup-editor", webpackFetchPriority: "high" */ './InlineWriteupEditor'
  )
  return loadedEditor
}

// What React gets instead of the editor when it can't be downloaded
const EditorFailed = { default: WriteupEditorPlaceholder }

const makeLazyEditor = () => lazy(() => {
  // Downloaded already: answer at once rather than in a promise, so React shows the editor
  // straight away and not the placeholder first
  if (loadedEditor) return { then: (resolve) => resolve(loadedEditor) }

  return loadWriteupEditor().catch((error) => {
    reportClientError('network_error', error.message, { action: 'loading the writeup editor' }, error.stack)
    return EditorFailed
  })
})

const LazyWriteupEditor = (props) => {
  // React.lazy remembers a failure for good, so trying again takes a new one
  const [Editor, setEditor] = useState(makeLazyEditor)

  return (
    <Suspense fallback={<WriteupEditorPlaceholder {...props} />}>
      <Editor {...props} onRetry={() => setEditor(makeLazyEditor())} />
    </Suspense>
  )
}

/**
 * Put this next to an Edit button: it starts the download once the page is up, so the editor is
 * there by the time the button is clicked.
 */
export const PreloadWriteupEditor = () => {
  useEffect(() => {
    // If it fails, the click tries again and says so
    if (!loadedEditor) loadWriteupEditor().catch(() => {})
  }, [])
  return null
}

export default LazyWriteupEditor
