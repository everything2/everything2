import React, { useState } from 'react'
import LinkNode from '../LinkNode'
import ConfirmActionModal from '../ConfirmActionModal'
import { urlParams, hrefWithParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'

/**
 * AltarOfSacrifice - Admin tool to remove writeups from a user.
 *
 * Workflow:
 * 1. Enter a username
 * 2. View their writeups with checkboxes (checked = to be removed)
 * 3. Submit to remove checked writeups (POST /api/admin/remove_writeups)
 *
 * Editor-only tool. ?author= and ?page= say whose writeups to list.
 */
const AltarOfSacrifice = ({ user }) => {
  const isEditor = !!user?.editor
  const params = urlParams()
  const author = params.text('author')
  const { data, error, reload } = usePageData(isEditor && author ? '/api/admin/writeups_by' : null, {
    author,
    page: params.text('page')
  })

  // Get current page node_id from global state instead of contentData
  const nodeId = window.e2?.node_id

  const [reason, setReason] = useState('')

  if (!isEditor) {
    return (
      <div className="altar">
        <div className="altar__error-box">
          <p>This tool is for editors only.</p>
        </div>
      </div>
    )
  }

  return (
    <div className="altar">
      <p className="altar__intro">
        Welcome to the mountaintop. Don&apos;t mind the blood.
      </p>

      <div className="altar__instructions">
        <h3 className="altar__instructions-title">Instructions</h3>
        <ol className="altar__instructions-list">
          <li>Enter a user&apos;s name in the box. Submit.</li>
          <li>Choose which writeups to spare (if any) from the list provided, or choose to remove all writeups at once.</li>
          <li>Confirm that you really want to do this.</li>
          <li>Repeat as necessary.</li>
          <li>Shed a tear, keep a minute&apos;s silence, then hold up the bloody heart to the crowd.</li>
        </ol>
      </div>

      {(!author || error) && (
        <StepInput nodeId={nodeId} error={error} />
      )}

      {author && !data && !error && <p>Loading...</p>}

      {data?.author && data.total === 0 && (
        <StepEmpty authorId={data.author.node_id} authorName={data.author.title} />
      )}

      {data?.author && data.total > 0 && (
        <StepSelect
          key={data.writeups.map((w) => w.node_id).join()}
          onRemoved={() => { setReason(''); reload() }}
          authorId={data.author.node_id}
          authorName={data.author.title}
          writeups={data.writeups}
          total={data.total}
          page={data.page}
          totalPages={data.total_pages}
          reason={reason}
          setReason={setReason}
        />
      )}
    </div>
  )
}

const StepInput = ({ nodeId, error }) => (
  <form method="get" className="altar__form">
    <input type="hidden" name="node_id" value={nodeId} />
    <fieldset className="altar__fieldset">
      <legend className="altar__legend">Step 1: the victim</legend>

      {error && (
        <p className="altar__error">{error}</p>
      )}

      <label className="altar__label">
        User name:{' '}
        <input
          type="text"
          name="author"
          className="altar__input"
          autoFocus
        />
      </label>
      {' '}
      <button type="submit" className="altar__btn">Submit</button>
    </fieldset>
  </form>
)

const StepEmpty = ({ authorId, authorName }) => (
  <fieldset className="altar__fieldset">
    <legend className="altar__legend">Nothing to do</legend>
    <p>
      <LinkNode id={authorId} display={authorName} /> has no writeups.
    </p>
  </fieldset>
)

const StepSelect = ({
  authorId,
  authorName,
  writeups: listed,
  total,
  page,
  totalPages,
  reason,
  setReason,
  onRemoved
}) => {
  // Those already removed, when some of the others couldn't be
  const [removed, setRemoved] = useState([])
  const writeups = listed.filter((w) => !removed.includes(w.node_id))

  // Track which writeups to remove (checked = remove)
  const [selectedForRemoval, setSelectedForRemoval] = useState(
    () => new Set(writeups.map(w => w.node_id))
  )
  // "Remove all of this author's writeups" (across pages) — sends author_id instead of a list
  const [removeAll, setRemoveAll] = useState(false)

  // Confirmation modal + submission state
  const [showConfirmModal, setShowConfirmModal] = useState(false)
  const [isSubmitting, setIsSubmitting] = useState(false)
  const [error, setError] = useState(null)

  const count = removeAll ? total : selectedForRemoval.size

  const toggleWriteup = (nodeId) => {
    setSelectedForRemoval(prev => {
      const next = new Set(prev)
      if (next.has(nodeId)) {
        next.delete(nodeId)
      } else {
        next.add(nodeId)
      }
      return next
    })
  }

  const selectAll = () => {
    setSelectedForRemoval(new Set(writeups.map(w => w.node_id)))
  }

  const selectNone = () => {
    setSelectedForRemoval(new Set())
  }

  const handleSubmitClick = (e) => {
    e.preventDefault()
    setError(null)
    if (count === 0) return
    if (!reason.trim()) {
      setError('A removal reason is required.')
      return
    }
    setShowConfirmModal(true)
  }

  const handleConfirmRemoval = async () => {
    setIsSubmitting(true)
    setError(null)
    const body = removeAll
      ? { author_id: authorId, reason: reason.trim() }
      : { writeup_ids: Array.from(selectedForRemoval), reason: reason.trim() }
    try {
      const res = await fetch('/api/admin/remove_writeups', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body)
      })
      const data = await res.json()
      if (!data.success) throw new Error(data.error || 'Removal failed')
      if (data.skipped?.length) {
        const nameOf = (id) => listed.find((w) => w.node_id === id)?.title || `writeup ${id}`
        setRemoved([...removed, ...data.removed])
        selectNone()
        setRemoveAll(false)
        setError(`Removed ${data.removed_count}. Not removed: ` +
          data.skipped.map((s) => `${nameOf(s.node_id)} (${s.reason})`).join(', '))
        setIsSubmitting(false)
        setShowConfirmModal(false)
        return
      }
      // They're drafts now. The new list replaces this step.
      onRemoved()
    } catch (err) {
      setError(err.message)
      setIsSubmitting(false)
      setShowConfirmModal(false)
    }
  }

  const pageDisplay = totalPages > 1 ? `: page ${page}` : ''

  return (
    <div className="altar__form">
      <fieldset className="altar__fieldset">
        <legend className="altar__legend">Step 2: show mercy (or not)</legend>

        <h3 className="altar__user-title">
          <LinkNode id={authorId} display={authorName} />&apos;s writeups{pageDisplay}
        </h3>

        <p className="altar__summary">
          Showing {writeups.length} of {total - removed.length} total writeups.
          {' '}{count} selected for removal.
        </p>

        {error && <p className="altar__error">{error}</p>}

        <div className="altar__actions">
          <button type="button" onClick={selectAll} className="altar__btn--small" disabled={removeAll}>
            Select All
          </button>
          {' '}
          <button type="button" onClick={selectNone} className="altar__btn--small" disabled={removeAll}>
            Select None
          </button>
        </div>

        <table className="altar__table">
          <thead>
            <tr>
              <th className="altar__th--axe">axe</th>
              <th className="altar__th--id">id</th>
              <th className="altar__th">title</th>
            </tr>
          </thead>
          <tbody>
            {writeups.map((wu, idx) => (
              <tr key={wu.node_id} className={idx % 2 === 1 ? 'altar__row--odd' : undefined}>
                <td className="altar__td--axe">
                  <input
                    type="checkbox"
                    checked={removeAll || selectedForRemoval.has(wu.node_id)}
                    disabled={removeAll}
                    onChange={() => toggleWriteup(wu.node_id)}
                  />
                </td>
                <td className="altar__td--id">{wu.node_id}</td>
                <td className="altar__td">
                  <LinkNode id={wu.node_id} display={wu.title} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>

        {/* Pagination */}
        {totalPages > 1 && (
          <Pagination
            page={page}
            totalPages={totalPages}
          />
        )}

        {/* Remove all option when paginated */}
        {totalPages > 1 && (
          <p className="altar__remove-all-option">
            <label>
              <input
                type="checkbox"
                checked={removeAll}
                onChange={(e) => setRemoveAll(e.target.checked)}
              />
              {' '}Remove <strong>all</strong> {total} of {authorName}&apos;s writeups
            </label>
          </p>
        )}

        <p className="altar__reason-field">
          <label>
            Reason for removal (required):{' '}
            <input
              type="text"
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              className="altar__reason-input"
              size="50"
              required
            />
          </label>
        </p>

        <p>
          <button
            type="button"
            onClick={handleSubmitClick}
            className="altar__btn--danger"
            title="Remove these writeups"
            disabled={count === 0}
          >
            Let the axe fall
          </button>
        </p>
      </fieldset>

      {/* Confirmation modal */}
      <ConfirmActionModal
        isOpen={showConfirmModal}
        onClose={() => setShowConfirmModal(false)}
        onConfirm={handleConfirmRemoval}
        title="Confirm Removal"
        message={`Do you really want to return ${count} writeup${count !== 1 ? 's' : ''} to draft status? This will remove them from public view.`}
        confirmLabel="Let the axe fall"
        confirmStyle="danger"
        isSubmitting={isSubmitting}
      />
    </div>
  )
}

const Pagination = ({ page, totalPages }) => {
  const pages = []
  for (let i = 1; i <= totalPages; i++) {
    pages.push(i)
  }

  return (
    <div className="altar__pagination">
      {page > 1 && (
        <a
          href={hrefWithParams({ page: page - 1 })}
          className="altar__link"
        >
          &laquo; Previous
        </a>
      )}
      {pages.map(p => (
        <span key={p}>
          {' '}
          {p === page ? (
            <strong>{p}</strong>
          ) : (
            <a
              href={hrefWithParams({ page: p })}
              className="altar__link"
            >
              {p}
            </a>
          )}
          {' '}
        </span>
      ))}
      {page < totalPages && (
        <a
          href={hrefWithParams({ page: page + 1 })}
          className="altar__link"
        >
          Next &raquo;
        </a>
      )}
    </div>
  )
}

export default AltarOfSacrifice
