import React, { useEffect, useRef, useState } from 'react'
import ConfirmActionModal from '../components/ConfirmActionModal'
import api from '../utils/api'

const FAILED = "That didn't work, and nothing has changed. Please reload the page and try again."

// Tells every list on the page that a writeup was hidden from New Writeups, or shown there again
export const announceHidden = (node_id, notnew) =>
  window.dispatchEvent(new CustomEvent('e2:writeupHidden', { detail: { node_id: Number(node_id), notnew: Boolean(notnew) } }))

// Takes a writeup out of New Writeups, or puts it back. Resolves to whether it's hidden now.
const changeHidden = async (node_id, action) => {
  const answer = await api.post(`/api/hidewriteups/${node_id}/action/${action}`).catch(() => ({}))
  if (!answer.node_id) throw new Error(answer.error || FAILED)
  return Boolean(answer.notnew)
}

/**
 * useHideWriteup - lets an editor hide a writeup from New Writeups, or show it there again, after
 * a dialog that says what that does. The dialog stays open until the server has answered.
 *
 *   onChanged(node_id, notnew)  when one was, here or somewhere else on the page: change the list on screen
 *
 * Returns { ask, dialog }: call ask({ node_id, title, author, notnew }) from the control, and put
 * dialog somewhere on the page.
 */
export const useHideWriteup = (onChanged) => {
  const [writeup, setWriteup] = useState(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(null)

  const changed = useRef(onChanged)
  changed.current = onChanged
  useEffect(() => {
    const hear = ({ detail }) => changed.current(detail.node_id, detail.notnew)
    window.addEventListener('e2:writeupHidden', hear)
    return () => window.removeEventListener('e2:writeupHidden', hear)
  }, [])

  const ask = (which) => {
    setError(null)
    setWriteup(which)
  }

  const confirm = async () => {
    setBusy(true)
    setError(null)
    try {
      announceHidden(writeup.node_id, await changeHidden(writeup.node_id, writeup.notnew ? 'show' : 'hide'))
      setWriteup(null)
    } catch (e) {
      setError(e.message)
    } finally {
      setBusy(false)
    }
  }

  const which = writeup && <><strong>{writeup.title}</strong>{writeup.author && <> by {writeup.author}</>}</>
  const dialog = writeup && (
    <ConfirmActionModal
      isOpen
      onClose={() => setWriteup(null)}
      onConfirm={confirm}
      title={writeup.notnew ? 'Show in New Writeups' : 'Hide from New Writeups'}
      message={writeup.notnew
        ? <>{which} will be listed in New Writeups again.</>
        : <>{which} won&apos;t be listed in New Writeups any more, except for editors. The writeup itself stays where it is, and you can show it again.</>}
      error={error}
      confirmLabel={writeup.notnew ? 'Show' : 'Hide'}
      confirmStyle="default"
      isSubmitting={busy}
    />
  )
  return { ask, dialog }
}

export default useHideWriteup
