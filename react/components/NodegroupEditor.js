import React, { useState, useEffect } from 'react'
import LinkNode from './LinkNode'
import { GroupEditorModal } from './GroupEditorBase'
import { getNodeTypeIcon, getNodeTypeIconStyle } from '../utils/nodeTypeIcons'
import { inOrder } from '../utils/e2nodeWriteups'
import { FaFolder } from 'react-icons/fa'

/**
 * NodegroupEditor - Modal for managing nodegroup members
 *
 * Unlike UsergroupEditor, this:
 * - Allows ANY node type (not just users/usergroups)
 * - Uses nodegroup_addable search scope
 * - Displays type-specific icons for each member
 * - Admin-only (no owner concept)
 *
 * Usage:
 *   <NodegroupEditor
 *     isOpen={boolean}
 *     onClose={() => setIsOpen(false)}
 *     nodegroup={{ node_id, title, group: [...] }}
 *     onUpdate={(updatedData) => { ... }}
 *   />
 */
const NodegroupEditor = ({ isOpen, onClose, nodegroup, onUpdate }) => {
  const [members, setMembers] = useState([])
  const [message, setMessage] = useState(null)

  // Start from the page's members when the modal opens. The page is told of each change made here,
  // so its list changing while open is no reason to start over (and lose an unsaved order).
  useEffect(() => {
    if (isOpen && nodegroup?.group) {
      setMembers(nodegroup.group.map(m => ({
        node_id: m.node_id,
        title: m.title,
        type: m.type || 'node',
        author: m.author || null
      })))
      setMessage(null)
    }
  }, [isOpen, nodegroup?.node_id]) // eslint-disable-line react-hooks/exhaustive-deps

  // The members as the server has them now, in the order they have here; a new one goes last
  const showMembers = (group) => setMembers((current) => inOrder(group, current.map((m) => m.node_id)))

  if (!isOpen || !nodegroup) return null

  // Search for any node type. The signal lets the editor cancel this fetch
  // when the user keeps typing — see useAutocompleteSearch.
  const handleSearch = async (query, { signal } = {}) => {
    const response = await fetch(
      `/api/node_search?q=${encodeURIComponent(query)}&scope=nodegroup_addable&group_id=${nodegroup.node_id}`,
      { signal }
    )
    const data = await response.json()
    return data.success ? data.results : []
  }

  // Add a member
  const handleAdd = async (item) => {
    const response = await fetch(`/api/nodegroups/${nodegroup.node_id}/action/addnode`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ node_ids: [item.node_id] })
    })
    const data = await response.json()

    if (data.success && data.group) {
      showMembers(data.group)
      if (onUpdate) onUpdate(data)
    } else if (data.error) {
      throw new Error(data.error)
    }
  }

  // Remove a member
  const handleRemove = async (member) => {
    const response = await fetch(`/api/nodegroups/${nodegroup.node_id}/action/removenode`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ node_ids: [member.node_id] })
    })
    const data = await response.json()

    if (data.success && data.group) {
      showMembers(data.group)
      if (onUpdate) onUpdate(data)
    } else if (data.error) {
      throw new Error(data.error)
    }
  }

  // Save reordering
  const handleSaveOrder = async (newOrder) => {
    const response = await fetch(`/api/nodegroups/${nodegroup.node_id}/action/reorder`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(newOrder)
    })
    const data = await response.json()

    if (data.success) {
      if (onUpdate) onUpdate(data)
    } else {
      throw new Error(data.error || 'Failed to save order')
    }
  }

  // Render search result with type icon
  const renderSearchResult = (result) => (
    <>
      <span className="group-editor__type-icon" style={getNodeTypeIconStyle(result.type)}>
        {getNodeTypeIcon(result.type, { size: 14 })}
      </span>
      <span className="group-editor__result-title">{result.title}</span>
      <span className="group-editor__result-type">{result.type}</span>
    </>
  )

  // Render member content with type icon and author
  const renderMemberContent = (member) => (
    <>
      <span className="group-editor__type-icon" style={getNodeTypeIconStyle(member.type)}>
        {getNodeTypeIcon(member.type, { size: 14 })}
      </span>
      <div className="group-editor__member-details">
        <LinkNode nodeId={member.node_id} title={member.title} />
        <span className="group-editor__type-label">{member.type}</span>
        {member.author && (
          <span className="group-editor__author-info">
            by <LinkNode nodeId={member.author.node_id} title={member.author.title} />
          </span>
        )}
      </div>
    </>
  )

  return (
    <GroupEditorModal
      isOpen={isOpen}
      onClose={onClose}
      title={`Edit: ${nodegroup.title}`}
      headerIcon={<FaFolder className="group-editor__header-icon" />}
      searchPlaceholder="Search for any node..."
      addLabel="Add Node"
      helpText="Drag members to reorder. Search for any node type to add."
      members={members}
      setMembers={setMembers}
      onSaveOrder={handleSaveOrder}
      renderMemberContent={renderMemberContent}
      onSearch={handleSearch}
      onAdd={handleAdd}
      onRemove={handleRemove}
      renderSearchResult={renderSearchResult}
      message={message}
      setMessage={setMessage}
    />
  )
}

export default NodegroupEditor
