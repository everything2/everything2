import React from 'react'
import NodeletContainer from '../NodeletContainer'
import WriteupEntry from '../WriteupEntry'
import ErrorNote from '../ErrorNote'
import api from '../../utils/api'

const RecentNodes = (props) => {
  const getRandomSaying = () => {
    const sayings = [
      "A trail of crumbs",
      "Footprints in the sand",
      "Are we there yet?",
      "A snapshot...",
      "The ghost of nodes past"
    ]
    return sayings[Math.floor(Math.random() * sayings.length)]
  }

  const getRandomButtonText = () => {
    const quotes = [
      "Cover my tracks",
      "Deny my past",
      "The Feds are knocking",
      "Wipe the slate clean"
    ]
    return quotes[Math.floor(Math.random() * quotes.length)]
  }

  const [saying] = React.useState(getRandomSaying())
  const [buttonText] = React.useState(getRandomButtonText())
  const [isClearing, setIsClearing] = React.useState(false)
  const [clearError, setClearError] = React.useState(null)

  const handleClearTracks = async (e) => {
    e.preventDefault()
    setIsClearing(true)
    setClearError(null)

    try {
      const data = await api.post('/api/preferences/set', { nodetrail: '' })
      if (data.success === 0) {
        setClearError(data.error || 'Your tracks were not cleared')
      } else if (props.onClearTracks) {
        // Clear tracks successful - update parent state
        props.onClearTracks()
      }
    } catch (error) {
      console.error('Error clearing tracks:', error)
      setClearError('Your tracks were not cleared. Please try again.')
    } finally {
      setIsClearing(false)
    }
  }

  if (!props.recentNodes || !Array.isArray(props.recentNodes) || props.recentNodes.length === 0) {
    return (
      <NodeletContainer
        id={props.id}
        title="Recent Nodes"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        <em className="recent-nodes__saying">{saying}</em>
      </NodeletContainer>
    )
  }

  return (
    <NodeletContainer
      id={props.id}
      title="Recent Nodes"
      showNodelet={props.showNodelet}
      nodeletIsOpen={props.nodeletIsOpen}
    >
      <em className="recent-nodes__saying recent-nodes__saying--with-list">
        {saying}:
      </em>
      <ol className="recent-nodes__list">
        {props.recentNodes.map((node, index) => (
          <WriteupEntry
            key={index}
            entry={node}
            mode="simple"
            className=""
          />
        ))}
      </ol>
      <ErrorNote>{clearError}</ErrorNote>
      <form onSubmit={handleClearTracks} className="nodeletfoot recent-nodes__foot">
        <input
          type="submit"
          name="schwammdrueber"
          value={buttonText}
          disabled={isClearing}
          className="recent-nodes__clear-btn"
        />
      </form>
    </NodeletContainer>
  )
}

export default RecentNodes
