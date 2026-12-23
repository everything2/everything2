import React, { useState } from 'react'
import LinkNode from '../LinkNode'
import { urlParams, hrefWithParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'

// What each var an editor may see is
const EDITOR_VAR_HELP = [
  { var: 'browser', desc: 'the web browser and operating system the noder is using' },
  { var: 'easter_eggs', desc: 'how many easter eggs the noder has' },
  { var: 'nodelets', desc: 'list of nodelets the noder has turned on, node_id and name' },
  { var: 'userstyle', desc: 'the Zen stylesheet the noder has active' },
  { var: 'wuhead', desc: 'the code for displaying the writeupheader' }
]

/**
 * TheOracle - User variable viewer/editor
 *
 * Used by both "The Oracle" and "The Oracle Classic"
 * - Regular mode: Enhanced UI with CE-restricted vars
 * - Classic mode: Raw display, admin only
 *
 * ?the_oracle_subject= lists that member's vars; ?userEdit=&varEdit= (admins) opens one to edit.
 * /api/oracle decides who may see what.
 */
const TheOracle = ({ data, user }) => {
  const { classic_mode } = data

  // Viewer role flags come from the global e2.user prop (#4390)
  const isAdmin = !!user?.admin
  const canUse = isAdmin || (!classic_mode && !!user?.editor)
  const denied = classic_mode
    ? 'Access denied. The Oracle Classic is restricted to administrators.'
    : 'Access denied. This tool is restricted to Content Editors and administrators.'

  const params = urlParams()
  const subject = params.text('the_oracle_subject')
  const [editUser, editVar] = [params.text('userEdit'), params.text('varEdit')]
  const editing = isAdmin && !!editUser && !!editVar

  const listed = usePageData(canUse && !editing && subject ? '/api/oracle/vars' : null, {
    user: subject,
    classic: !!classic_mode
  })
  const opened = usePageData(editing ? '/api/oracle/var' : null, { user: editUser, var: editVar })
  const search_result = listed.data
  const edit_mode = opened.data
  const error = canUse ? listed.error || opened.error : denied

  const [searchUser, setSearchUser] = useState('')
  const [typedValue, setNewValue] = useState(null)
  const newValue = typedValue ?? edit_mode?.value ?? ''
  const [saving, setSaving] = useState(false)
  const [saveError, setSaveError] = useState(null)

  const nodeId = window.e2?.node_id || ''

  if (error) {
    return <div className="error-message">{error}</div>
  }

  if (editing && !edit_mode) {
    return <div className="the-oracle"><p>Loading...</p></div>
  }

  // Edit mode - show form to edit a specific variable. Save POSTs to the
  // admin-only API (#4405) rather than GET-submitting a render-time mutation;
  // on success we reload into the user's var listing so the new value shows.
  if (edit_mode) {
    const handleSave = async (e) => {
      e.preventDefault()
      setSaving(true)
      setSaveError(null)
      try {
        const res = await fetch('/api/oracle/setvar', {
          method: 'POST',
          credentials: 'same-origin',
          headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
          body: JSON.stringify({
            user: edit_mode.username,
            var: edit_mode.var_name,
            value: newValue,
          }),
        })
        const result = res.ok ? await res.json() : null
        if (result && result.success) {
          window.location.href =
            hrefWithParams({ the_oracle_subject: edit_mode.username, userEdit: null, varEdit: null })
        } else {
          setSaveError((result && result.error) || 'Failed to save')
          setSaving(false)
        }
      } catch (err) {
        setSaveError(err.message || 'Failed to save')
        setSaving(false)
      }
    }

    return (
      <div className="the-oracle">
        <form onSubmit={handleSave}>
          <p>
            Editing <strong>{edit_mode.username}</strong> - var{' '}
            <strong>{edit_mode.var_name}</strong>
          </p>

          <p>
            <strong>Old Value:</strong> {edit_mode.value || <em>(empty)</em>}
          </p>

          <p>
            <strong>New Value:</strong>{' '}
            <input
              type="text"
              value={newValue}
              onChange={(e) => setNewValue(e.target.value)}
              size={50}
              disabled={saving}
            />
          </p>

          {saveError && <div className="oracle__error">{saveError}</div>}

          <button type="submit" className="oracle__btn" disabled={saving}>
            {saving ? 'Saving…' : 'Save'}
          </button>
        </form>
      </div>
    )
  }

  return (
    <div className="the-oracle">
      {/* Welcome / Search form */}
      <form method="GET" className="oracle__form">
        <input type="hidden" name="node_id" value={nodeId} />

        <p>Welcome to the User Oracle. Please enter a user name</p>

        <input
          type="text"
          name="the_oracle_subject"
          value={searchUser}
          onChange={(e) => setSearchUser(e.target.value)}
          size={30}
        />{' '}
        <button type="submit" className="oracle__btn">
          Look Up
        </button>
      </form>

      {/* CE Help text (only for CEs who aren't admins) */}
      {!isAdmin && (
        <div className="oracle__ce-help">
          <p>
            As a content editor, you can view an abbreviated list of user settings.
            <br />
            Any given variable will not be displayed unless the user has turned it on
            at least once. 1=on, 0 or blank=off
          </p>
          <dl>
            {EDITOR_VAR_HELP.map((item) => (
              <React.Fragment key={item.var}>
                <dt>
                  <strong>{item.var}</strong>
                </dt>
                <dd>{item.desc}</dd>
              </React.Fragment>
            ))}
          </dl>
        </div>
      )}

      {subject && !search_result && <p>Loading...</p>}

      {/* Search results */}
      {search_result && (
        <div>
          <h3>
            Variables for{' '}
            <LinkNode
              node_id={search_result.user_id}
              title={search_result.username}
              type="user"
            />
          </h3>

          <table className="oracle__table">
            <tbody>
              {search_result.vars.map((v, idx) => (
                <tr
                  key={v.key}
                  className={idx % 2 === 0 ? 'oracle__row--even' : 'oracle__row--odd'}
                >
                  <td className="oracle__td">
                    <strong>{v.key}</strong>
                  </td>
                  <td className="oracle__td">=</td>
                  <td className="oracle__td">
                    {/* Code formatting for customstyle */}
                    {v.is_code ? (
                      <pre className="oracle__code">
                        <small>{v.value}</small>
                      </pre>
                    ) : v.is_nodelet_list && v.value ? (
                      // Personal nodelet as list of links
                      <div>
                        {v.value.split(/<br>/i).map(
                          (item, i) =>
                            item && (
                              <div key={i}>
                                [{item}]
                              </div>
                            )
                        )}
                      </div>
                    ) : (
                      // Normal value with CSV spacing
                      <span>{v.value?.toString().replace(/,/g, ', ')}</span>
                    )}

                    {/* Edit link (admin only) */}
                    {isAdmin && (
                      <>
                        {' '}
                        <a
                          href={hrefWithParams({
                            userEdit: search_result.username,
                            varEdit: v.key,
                            the_oracle_subject: null
                          })}
                        >
                          edit
                        </a>
                      </>
                    )}

                    {/* IP Hunter link */}
                    {v.ip_hunter_id && v.value && (
                      <>
                        <br />
                        <small>
                          <a
                            href={`?node_id=${v.ip_hunter_id}&hunt_ip=${encodeURIComponent(
                              v.value
                            )}`}
                          >
                            (check other users with this IP)
                          </a>
                        </small>
                      </>
                    )}

                    {/* Resolved single node reference */}
                    {v.resolved_title && !v.resolved_list && (
                      <>
                        <br />
                        <small>
                          (<LinkNode node_id={v.resolved_id} title={v.resolved_title} />)
                        </small>
                      </>
                    )}

                    {/* Resolved list of nodes */}
                    {v.resolved_list && v.resolved_list.length > 0 && (
                      <div className="oracle__resolved-list">
                        {v.resolved_list.map((item) => (
                          <div key={item.node_id}>
                            {item.missing ? (
                              <span className="oracle__error">
                                ERROR: Node {item.node_id} not found!
                              </span>
                            ) : (
                              <LinkNode node_id={item.node_id} title={item.title} />
                            )}
                          </div>
                        ))}
                      </div>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  )
}

export default TheOracle
