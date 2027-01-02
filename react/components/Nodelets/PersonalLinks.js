import React, { useState } from 'react'
import NodeletContainer from '../NodeletContainer'
import LinkNode from '../LinkNode'
import api from '../../utils/api'
import { useOneAtATime } from '../../hooks/useOneAtATime'

const PersonalLinks = (props) => {
  // Local state for nodelet data
  const [personalLinks, setPersonalLinks] = useState(props.personalLinks || [])
  const [canAddCurrent, setCanAddCurrent] = useState(props.canAddCurrent || false)
  const [currentNodeTitle, setCurrentNodeTitle] = useState(props.currentNodeTitle || '')

  // UI state
  const [isAdding, setIsAdding] = useState(false)
  const [deletingIndex, setDeletingIndex] = useState(null)
  const [error, setError] = useState(null)

  // Update local state when props change (e.g., navigating to different page)
  React.useEffect(() => {
    const rawLinks = props.personalLinks
    const links = Array.isArray(rawLinks) ? rawLinks : []
    const title = props.currentNodeTitle || ''

    setPersonalLinks(links)
    setCurrentNodeTitle(title)

    // Calculate if we can add current node
    // Default limits (should match API)
    const itemLimit = 20
    const charLimit = 1000

    if (title && links.length < itemLimit) {
      const currentChars = links.reduce((sum, link) => sum + link.length, 0)
      const titleLength = title.length

      const underCharLimit = (currentChars + titleLength) <= charLimit

      setCanAddCurrent(underCharLimit)
    } else {
      setCanAddCurrent(false)
    }
  }, [props.personalLinks, props.currentNodeTitle])

  const updateFromAPIResponse = (data) => {
    const links = data.links || []
    setPersonalLinks(links)

    // Calculate if we can add current node based on limits
    // This is done client-side since we already have currentNodeTitle from props
    if (currentNodeTitle && data.item_limit && data.char_limit) {
      const currentCount = links.length
      const currentChars = data.total_chars || 0
      const titleLength = currentNodeTitle.length

      const underItemLimit = currentCount < data.item_limit
      const underCharLimit = (currentChars + titleLength) <= data.char_limit

      setCanAddCurrent(underItemLimit && underCharLimit)
    } else {
      setCanAddCurrent(false)
    }
  }

  const addCurrent = useOneAtATime(async () => {
    setIsAdding(true)
    setError(null)

    try {
      const data = await api.post('/api/personallinks/add', { title: currentNodeTitle })
      if (data.success === 0) throw new Error(data.error || 'Failed to add link')
      updateFromAPIResponse(data)
    } catch (err) {
      setError(err.message)
    } finally {
      setIsAdding(false)
    }
  })

  const handleAddCurrent = (e) => {
    e.preventDefault()
    addCurrent()
  }

  // By its place in the list, and the title, so that it's the one they see that goes
  const handleDelete = useOneAtATime(async (index) => {
    setDeletingIndex(index)
    setError(null)

    try {
      const data = await api.delete(`/api/personallinks/delete/${index}?title=${encodeURIComponent(personalLinks[index])}`)
      if (data.success === 0) throw new Error(data.error || 'Failed to delete link')
      updateFromAPIResponse(data)
    } catch (err) {
      setError(err.message)
    } finally {
      setDeletingIndex(null)
    }
  })

  if (props.isGuest) {
    return (
      <NodeletContainer
        id={props.id}
        title="Personal Links"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        <p className="personal-links__guest-message">You must log in first.</p>
      </NodeletContainer>
    )
  }

  if (!personalLinks || !Array.isArray(personalLinks) || personalLinks.length === 0) {
    return (
      <NodeletContainer
        id={props.id}
        title="Personal Links"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        {(error || canAddCurrent) && (
          <div className="nodeletfoot personal-links__foot--empty">
            {error && (
              <div className="personal-links__error">
                {error}
              </div>
            )}
            {canAddCurrent && (
              <a
                href="#"
                onClick={handleAddCurrent}
                className={`action personal-links__add-link${isAdding ? ' personal-links__add-link--adding' : ''}`}
              >
                {isAdding ? 'adding...' : `add "${currentNodeTitle}"`}
              </a>
            )}
          </div>
        )}
      </NodeletContainer>
    )
  }

  return (
    <NodeletContainer
      id={props.id}
      title="Personal Links"
      showNodelet={props.showNodelet}
      nodeletIsOpen={props.nodeletIsOpen}
    >
      <ul className="linklist personal-links__list">
        {personalLinks.map((link, index) => (
          <li key={index} className="personal-links__item">
            <LinkNode title={link} />
            <a
              href="#"
              onClick={(e) => {
                e.preventDefault()
                handleDelete(index)
              }}
              className={`personal-links__delete${deletingIndex === index ? ' personal-links__delete--deleting' : ''}`}
              title="Remove this link"
            >
              {deletingIndex === index ? '...' : '[x]'}
            </a>
          </li>
        ))}
      </ul>
      {(error || canAddCurrent) && (
        <div className="nodeletfoot personal-links__foot">
          {error && (
            <div className="personal-links__error">
              {error}
            </div>
          )}
          {canAddCurrent && (
            <a
              href="#"
              onClick={handleAddCurrent}
              className={`action personal-links__add-link${isAdding ? ' personal-links__add-link--adding' : ''}`}
            >
              {isAdding ? 'adding...' : `add "${currentNodeTitle}"`}
            </a>
          )}
        </div>
      )}
    </NodeletContainer>
  )
}

export default PersonalLinks
