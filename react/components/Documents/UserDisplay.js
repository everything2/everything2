import React, { useState } from 'react'
import { FaUserCog, FaHandHoldingHeart, FaStar, FaRegStar } from 'react-icons/fa'
import LinkNode from '../LinkNode'
import { renderE2Content } from '../Editor/E2HtmlSanitizer'
import MessageBox from '../MessageBox'
import UserToolsModal from '../UserToolsModal'
import TimeSince from '../TimeSince'
import { useIsMobile } from '../../hooks/useMediaQuery'
import { formatDate as formatUtcDate, isValidDate as isValidUtcDate } from '../../utils/dateFormat'

/**
 * UserDisplay - Display page for user nodes (homenodes)
 *
 * Migrated from Everything::Delegation::htmlpage::user_display_page
 * Preserves the legacy HTML structure: #homenodeheader, #homenodepicbox, #userinfo dl, etc.
 */
const UserDisplay = ({ data, e2 }) => {
  const isMobile = useIsMobile()
  const [isToolsModalOpen, setIsToolsModalOpen] = useState(false)
  const [isFavorited, setIsFavorited] = useState(data?.is_favorited || false)
  const [favoriteLoading, setFavoriteLoading] = useState(false)
  const [favoriteError, setFavoriteError] = useState(null)
  const [isInfected, setIsInfected] = useState(data?.is_infected || false)
  const [cureLoading, setCureLoading] = useState(false)
  const [cureMessage, setCureMessage] = useState(null)

  // Helper to render E2 content with link parsing and HTML entity decoding
  const renderContent = (text) => {
    if (!text) return null
    const { html } = renderE2Content(text, { applyBreakTags: false })
    return <span dangerouslySetInnerHTML={{ __html: html }} />
  }

  if (!data || !data.user) return null

  const { user, viewer, is_own, is_ignored, message_count, recent_writeup_count, is_infected, daily_votes_and_cools: daily } = data

  // Shared UTC-aware date helpers (utils/dateFormat). Return JSX fallback here
  // because legacy E2 used `forever` as the sentinel for "no date".
  const isValidDate = isValidUtcDate
  const formatDate = (isoDate) => formatUtcDate(isoDate) ?? <em>forever</em>

  // Handle favorite/unfavorite toggle
  const handleFavoriteToggle = async () => {
    if (favoriteLoading) return
    setFavoriteLoading(true)
    setFavoriteError(null)

    try {
      const action = isFavorited ? 'unfavorite' : 'favorite'
      const response = await fetch(`/api/favorites/${user.node_id}/action/${action}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' }
      })
      const result = await response.json()
      if (result.success) {
        setIsFavorited(result.is_favorited)
      } else {
        setFavoriteError(result.error || 'Could not change your favorites')
      }
    } catch (err) {
      console.error('Failed to toggle favorite:', err)
      setFavoriteError('Network error while changing your favorites')
    } finally {
      setFavoriteLoading(false)
    }
  }

  // Handle cure infection (admin only)
  const handleCureInfection = async () => {
    if (cureLoading) return
    setCureLoading(true)
    setCureMessage(null)

    try {
      const response = await fetch('/api/user/cure', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ user_id: user.node_id })
      })
      const result = await response.json()
      if (result.success) {
        setIsInfected(false)
        setCureMessage('Infection cured successfully')
      } else {
        setCureMessage(result.error || 'Failed to cure infection')
      }
    } catch (err) {
      console.error('Failed to cure infection:', err)
      setCureMessage('Network error while curing infection')
    } finally {
      setCureLoading(false)
    }
  }

  // Determine if we should show the icon row
  const showIconRow = !viewer.is_guest && (
    !is_own || // Always show for other users
    Boolean(viewer.is_editor || viewer.is_chanop || viewer.is_admin) // Show for admins on own profile
  )

  return (
    <div className="user-display">
      {/* Homenode action chips — moved out of #homenodeheader (was absolutely
          positioned in the top-right corner, where the icons were too easy to
          miss; #4008, also fool4luv 2026-01-20). Now a top strip that flows
          above the header, with one-word labels per chip, wrapping naturally
          on narrow viewports. */}
      {showIconRow && (
        <div className="user-display__icon-row">
          {/* `!!` coerces — these come from Perl as 0/1 numbers, so a falsy
              `||` chain ends with the literal `0` and React would render it. */}
          {!!(viewer.is_editor || viewer.is_chanop || viewer.is_admin) && (
            <button
              onClick={() => setIsToolsModalOpen(true)}
              className="user-display__icon-btn"
              title="User Tools"
            >
              <FaUserCog />
              <span className="user-display__icon-label">Admin</span>
            </button>
          )}
          {!is_own && (
            <button
              onClick={handleFavoriteToggle}
              disabled={favoriteLoading}
              title={isFavorited ? `Stop notifications for ${user.title}'s writeups` : `Get notifications for ${user.title}'s writeups`}
              className={`user-display__icon-btn ${isFavorited ? 'user-display__icon-btn--favorited' : 'user-display__icon-btn--favorite'}`}
            >
              {isFavorited ? <FaStar /> : <FaRegStar />}
              <span className="user-display__icon-label">{isFavorited ? 'Favorited' : 'Favorite'}</span>
            </button>
          )}
          {!is_own && (viewer.is_editor || (e2?.user?.level >= 11)) && (
            <a
              href={`/title/Sanctify%20user?recipient=${encodeURIComponent(user.title)}`}
              title={`Sanctify ${user.title}`}
              className="user-display__icon-link"
            >
              <FaHandHoldingHeart />
              <span className="user-display__icon-label">Sanctify</span>
            </a>
          )}
          {!is_own && !user.hidemsgme && (
            <MessageBox recipientId={user.node_id} recipientTitle={user.title} showAsIcon={true} />
          )}
        </div>
      )}

      {favoriteError && <p className="user-display__cure-message" role="alert">{favoriteError}</p>}

      {/* Homenode header - matches legacy #homenodeheader. Icon row was
          previously absolutely positioned inside this div; now lives above
          it as a top strip (#4008). */}
      <div id="homenodeheader">

        {/* Infected user warning - primitive bot detection, only visible to editors */}
        {Boolean(isInfected) && Boolean(viewer.is_editor) && (
          <div id="homenode_infection" className="warning">
            <div>
              <img src="/static/biohazard.png" alt="Biohazard Sign" title="User is infected" />
              <p>
                This user is{' '}
                <LinkNode type="oppressor_superdoc" title="Infected Users" display="infected" />.
              </p>
            </div>
            {!!viewer.is_admin && (
              <div>
                <img src="/static/physician.png" alt="Physician Sign" />
                <p>
                  <button
                    onClick={handleCureInfection}
                    disabled={cureLoading}
                    className="user-display__cure-btn"
                  >
                    {cureLoading ? 'Curing...' : 'Cure Infection'}
                  </button>
                </p>
              </div>
            )}
          </div>
        )}
        {/* Outside the warning, which goes away once cured */}
        {cureMessage && <p className="user-display__cure-message" role="status">{cureMessage}</p>}

        {/* Account lock warning for editors */}
        {user.acctlock && !!viewer.is_editor && (
          <p>
            <big><strong>Account locked</strong></big> by{' '}
            <LinkNode nodeId={user.acctlock.node_id} title={user.acctlock.title} />
          </p>
        )}

        {/* Mobile layout: Edit Profile button only — the image moves
            below the user info dl (#4018). Keeping the button here so it's
            tappable above the fold; only the picture (decorative on mobile)
            is deferred below the info bars. */}
        {isMobile && Boolean(is_own) && (
          <div className={user.imgsrc ? 'user-display__edit-link-wrapper--mobile' : 'user-display__edit-link-wrapper--mobile-no-img'}>
            <a
              href={`/user/${encodeURIComponent(user.title)}?displaytype=edit`}
              className="user-display__edit-link"
            >
              Edit Profile
            </a>
          </div>
        )}

        {/* Desktop layout: floated image box (CSS handles float) */}
        {!isMobile && (
          <div id="homenodepicbox">
            {user.imgsrc_url && (
              <img
                src={user.imgsrc_url}
                alt={`${user.title}'s image`}
                id="userimage"
                className="user-display__desktop-img"
              />
            )}

            {/* Edit Profile button for own profile */}
            {Boolean(is_own) && (
              <p className={user.imgsrc ? 'user-display__edit-link-wrapper' : 'user-display__edit-link-wrapper--no-img'}>
                <a
                  href={`/user/${encodeURIComponent(user.title)}?displaytype=edit`}
                  id="usereditlink"
                  className="user-display__edit-link user-display__edit-link--desktop"
                >
                  Edit Profile
                </a>
              </p>
            )}
          </div>
        )}

        {/* User info */}
        <dl id="userinfo">
          {/* Message forward alias */}
          {user.message_forward_to && (
            <>
              <dt>is a messaging forward for</dt>
              <dd>
                <LinkNode
                  nodeId={user.message_forward_to.node_id}
                  title={user.message_forward_to.title}
                />
              </dd>
            </>
          )}

          {/* User since */}
          <dt>user since</dt>
          <dd>
            {formatDate(user.createtime)}
            {isValidDate(user.createtime) && (
              <> (<TimeSince timestamp={user.createtime} />)</>
            )}
          </dd>

          {/* Last seen - respects hidelastseen unless viewer is editor */}
          {(!user.hidelastseen || viewer.is_editor) && user.lasttime && (
            <>
              <dt>last seen</dt>
              <dd>
                {formatDate(user.lasttime)}
                {isValidDate(user.lasttime) && (
                  <> (<TimeSince timestamp={user.lasttime} />)</>
                )}
              </dd>
            </>
          )}

          {/* Number of writeups */}
          <dt>number of write-ups</dt>
          <dd>
            <a href={`/user/${encodeURIComponent(user.title)}/writeups`}>
              {user.numwriteups}
            </a>
          </dd>

          {/* Recent writeups (if enabled) */}
          {recent_writeup_count !== undefined && (
            <>
              <dt>number of write-ups within last year</dt>
              <dd>{recent_writeup_count || <em>none!</em>}</dd>
            </>
          )}

          {/* Level / Experience */}
          <dt>level / experience</dt>
          <dd>
            {user.leveltitle} ({user.level}) / {user.experience} XP
          </dd>

          {/* GP - only for self or admin */}
          {(Boolean(is_own) || Boolean(viewer.is_admin)) && user.GP !== undefined && (
            <>
              <dt>GP</dt>
              <dd>{user.GP}</dd>
            </>
          )}

          {/* Your daily votes and C!s: own homenode only, unless hidden (hidevotedata) */}
          {daily && (
            <>
              <dt>your daily votes and C!s</dt>
              <dd className="user-display__daily-votes">
                <strong>{daily.votes_left}</strong>
                <small> / {daily.votes}</small> votes &nbsp;|&nbsp; <strong>{daily.cools_left}</strong>
                <small> / {daily.cools}</small> C!s
              </dd>
            </>
          )}

          {/* C!s spent */}
          {user.cools_spent > 0 && (
            <>
              <dt>C!s spent</dt>
              <dd>
                <LinkNode
                  type="superdoc"
                  title="Cool Archive"
                  params={{ foruser: user.title }}
                  display={String(user.cools_spent)}
                />
              </dd>
            </>
          )}

          {/* Mission drive - only show if non-empty */}
          {user.mission && user.mission.trim() && (
            <>
              <dt>mission drive within everything</dt>
              <dd>{renderContent(user.mission)}</dd>
            </>
          )}

          {/* Specialties - only show if non-empty */}
          {user.specialties && user.specialties.trim() && (
            <>
              <dt>specialties</dt>
              <dd>{renderContent(user.specialties)}</dd>
            </>
          )}

          {/* School/company - only show if non-empty */}
          {user.employment && user.employment.trim() && (
            <>
              <dt>school/company</dt>
              <dd>{renderContent(user.employment)}</dd>
            </>
          )}

          {/* Motto - only show if non-empty */}
          {user.motto && user.motto.trim() && (
            <>
              <dt>motto</dt>
              <dd>{renderContent(user.motto)}</dd>
            </>
          )}

          {/* Usergroup memberships */}
          {user.groups && user.groups.length > 0 && (
            <>
              <dt>member of</dt>
              <dd>
                {user.groups.map((group, index) => (
                  <React.Fragment key={group.node_id}>
                    {index > 0 && ', '}
                    <LinkNode type="usergroup" title={group.title} />
                  </React.Fragment>
                ))}
              </dd>
            </>
          )}

          {/* Categories maintained */}
          {user.categories && user.categories.length > 0 && (
            <>
              <dt>categories maintained</dt>
              <dd>
                {user.categories.map((cat, index) => (
                  <React.Fragment key={cat.node_id}>
                    {index > 0 && ', '}
                    <LinkNode nodeId={cat.node_id} title={cat.title} />
                  </React.Fragment>
                ))}
              </dd>
            </>
          )}

          {/* Most recent writeup */}
          {user.lastnoded && user.lastnoded.e2node && (
            <>
              <dt>most recent writeup</dt>
              <dd>
                <LinkNode
                  nodeId={user.lastnoded.writeup.node_id}
                  title={user.lastnoded.e2node.title}
                />
              </dd>
            </>
          )}

          {/* Drafts link */}
          {!viewer.is_guest && (
            <>
              <dt>things in progress</dt>
              <dd>
                {is_own ? (
                  <LinkNode type="superdoc" title="Drafts" display="Your drafts" />
                ) : (
                  <LinkNode
                    type="superdoc"
                    title="Drafts"
                    params={{ other_user: user.title }}
                    display={`${user.title}'s drafts`}
                  />
                )}
              </dd>
            </>
          )}

          {/* Messages from this user */}
          {!viewer.is_guest && message_count > 0 && (
            <>
              <dt>{is_own ? 'talking to yourself' : '/msgs from me'}</dt>
              <dd>
                <LinkNode
                  type="superdoc"
                  title="message inbox"
                  params={{ fromuser: user.title }}
                  display={`${message_count} message${message_count === 1 ? '' : 's'}`}
                />
              </dd>
            </>
          )}
        </dl>

        {/* Mobile homenode picture — placed AFTER the user info bars so
            the most-useful content (writeups count, dates, level) appears
            first on small screens (#4018). URL comes from the server via
            imgsrc_url so the dev environment can swap in a local stub for
            root without masking real 404s for other users in production. */}
        {isMobile && user.imgsrc_url && (
          <div className="user-display__mobile-image">
            <img
              src={user.imgsrc_url}
              alt={`${user.title}'s image`}
              className="user-display__mobile-img"
            />
          </div>
        )}
      </div>

      <hr className="clear" />

      {/* Homenode text content */}
      <table width="100%" id="homenodetext">
        <tbody>
          <tr>
            <td>
              {/* Registration entries (profile data) */}
              {!viewer.is_guest && !is_ignored && user.registrations && user.registrations.length > 0 && (
                <table className="registries">
                  <tbody>
                    {user.registrations.map((reg, index) => (
                      <tr key={index}>
                        <td>
                          <LinkNode
                            nodeId={reg.registry.node_id}
                            title={reg.registry.title}
                          />
                        </td>
                        <td>{renderContent(reg.data)}</td>
                        <td>{renderContent(reg.comments)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}

              {/* User bio (doctext) */}
              <div className="content">
                {user.doctext ? (
                  <div dangerouslySetInnerHTML={{ __html: renderE2Content(user.doctext).html }} />
                ) : (
                  <p><em>This user has not written a bio yet.</em></p>
                )}
              </div>
            </td>
          </tr>
        </tbody>
      </table>

      {/* Bookmarks */}
      {user.bookmarks && user.bookmarks.length > 0 && (
        <div className="bookmarks-section">
          <h2>Bookmarks</h2>
          <ul className="linklist" id="bookmarklist">
            {user.bookmarks.map((bookmark) => (
              <li key={bookmark.node_id}>
                <LinkNode nodeId={bookmark.node_id} title={bookmark.title} />
              </li>
            ))}
          </ul>
        </div>
      )}

      {/* User Tools Modal - for editors/chanops/admins (including on own profile) */}
      {Boolean(viewer.is_editor || viewer.is_chanop || viewer.is_admin) && (
        <UserToolsModal
          user={user}
          viewer={viewer}
          isOpen={isToolsModalOpen}
          onClose={() => setIsToolsModalOpen(false)}
        />
      )}
    </div>
  )
}

export default UserDisplay
