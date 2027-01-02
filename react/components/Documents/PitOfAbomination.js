import React from 'react'
import UserInteractionsManager from '../UserInteractions/UserInteractionsManager'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * PitOfAbomination - Modern React replacement for the legacy Perl page
 *
 * Provides a theatrical interface for blocking users with updated terminology:
 * - "Abominate" = Block user's writeups and/or messages
 * - "Relent" = Unblock user
 * Styles in CSS: .pit-of-abomination__*
 */
const PitOfAbomination = ({ user }) => {
  const { data, error } = usePageData('/api/userinteractions/')

  return (
    <div className="pit-of-abomination">
      <div className="pit-of-abomination__header">Pit of Abomination</div>

      <div className="pit-of-abomination__preamble">
        For they are an Offense in thine Eyes, and that thine Eyes might be freed from the sight
        of their Works, thou mayest abominate them here. And their feeble Screeds shall not appear
        in that List which is callèd New Writeups, nor shall they be shewn amongst the Works of
        the Worthy in the Nodes of E2. Yet still mayest thou seek them out when thy Fancy is such.
      </div>

      <div className="pit-of-abomination__help-text">
        <div className="pit-of-abomination__help-title">What does blocking do?</div>
        <ul className="pit-of-abomination__help-list">
          <li><strong>Hide writeups:</strong> Keeps this user's writeups out of your New Writeups list, and off writeup pages (a line below the writeups says how many, and can show them)</li>
          <li><strong>Block messages:</strong> Prevents this user from sending you private messages or chat</li>
        </ul>
        <div className="pit-of-abomination__help-note">
          You can enable either or both options for each user. Blocked users can still see your
          content and interact with it normally - this only affects what you see.
        </div>
      </div>

      {error && <p>{error}</p>}
      {!error && !data && <Loading />}
      {!error && data && <UserInteractionsManager initialBlocked={data.blocked_users} currentUser={user} />}
    </div>
  )
}

export default PitOfAbomination
