import React, { Suspense, lazy, useEffect, useState } from 'react'
import ConfirmActionModal from '../components/ConfirmActionModal'
import { reportClientError } from './reportClientError'

/**
 * lazyDialog - a dialog that is downloaded the first time someone opens it
 *
 * Most visitors never open most of them, so the pages that can don't bring them along.
 *
 *   load    () => import('./TheDialog')
 *   action  what was being done, for the error report: 'opening the admin tools'
 *
 * Returns the component. Give it what the dialog takes; isOpen and onClose are needed here too.
 */
export const lazyDialog = ({ load, action }) => {
  let loaded = null

  // What React gets instead of the dialog when it can't be downloaded
  const Failed = ({ isOpen, onClose, onRetry }) => (
    <ConfirmActionModal
      isOpen={isOpen}
      onClose={onClose}
      onConfirm={onRetry}
      title="That didn't open"
      message="It couldn't be downloaded. Please try again."
      confirmLabel="Try again"
      confirmStyle="default"
    />
  )

  const makeDialog = () => lazy(() => {
    // Downloaded already: answer at once rather than in a promise, so it opens straight away
    if (loaded) return { then: (resolve) => resolve(loaded) }
    return load().then((module) => { loaded = module; return module }, (error) => {
      reportClientError('network_error', error.message, { action }, error.stack)
      return { default: Failed }
    })
  })

  const LazyDialog = (props) => {
    const { isOpen } = props
    const [wanted, setWanted] = useState(isOpen)
    // React.lazy remembers a failure for good, so trying again takes a new one
    const [Dialog, setDialog] = useState(makeDialog)
    useEffect(() => { if (isOpen) setWanted(true) }, [isOpen])

    // It stays once it has been open, as a dialog keeps what was typed in it
    if (!isOpen && !wanted) return null
    return (
      <Suspense fallback={null}>
        <Dialog {...props} onRetry={() => setDialog(makeDialog())} />
      </Suspense>
    )
  }
  return LazyDialog
}
