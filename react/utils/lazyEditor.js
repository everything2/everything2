import React, { Suspense, lazy, useState } from 'react'
import { reportClientError } from './reportClientError'

/**
 * lazyEditor - an editor that is downloaded when someone needs it (#4608)
 *
 * TipTap is large and most visitors never write, so pages that can turn into an editor show it
 * with this rather than importing it.
 *
 *   load         () => import('./TheEditor')
 *   Placeholder  shown while it downloads, with the editor's own props. If the download fails it is
 *                shown again with onRetry, which tries once more.
 *   action       what was being done, for the error report: 'loading the writeup editor'
 *
 * Returns { LazyEditor, loadEditor }: the component, and a way to start the download early.
 */
export const lazyEditor = ({ load, Placeholder, action }) => {
  let loadedEditor = null

  const loadEditor = async () => {
    loadedEditor = loadedEditor || await load()
    return loadedEditor
  }

  // What React gets instead of the editor when it can't be downloaded
  const EditorFailed = { default: Placeholder }

  const makeLazyEditor = () => lazy(() => {
    // Downloaded already: answer at once rather than in a promise, so React shows the editor
    // straight away and not the placeholder first
    if (loadedEditor) return { then: (resolve) => resolve(loadedEditor) }

    return loadEditor().catch((error) => {
      reportClientError('network_error', error.message, { action }, error.stack)
      return EditorFailed
    })
  })

  const LazyEditor = (props) => {
    // React.lazy remembers a failure for good, so trying again takes a new one
    const [Editor, setEditor] = useState(makeLazyEditor)

    return (
      <Suspense fallback={<Placeholder {...props} />}>
        <Editor {...props} onRetry={() => setEditor(makeLazyEditor())} />
      </Suspense>
    )
  }

  return { LazyEditor, loadEditor }
}
