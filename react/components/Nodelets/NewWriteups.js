import React from 'react'
import WriteupEntry from '../WriteupEntry'
import NewWriteupsFilter from '../NewWriteupsFilter'
import LinkNode from '../LinkNode'
import NodeletContainer from '../NodeletContainer'
import { usePolling } from '../../hooks/usePolling'
import { useHideWriteup } from '../../hooks/useHideWriteup'

const NewWriteups = (props) => {
  const [writeups, setWriteups] = React.useState(props.newWriteups || [])

  // Load new writeups from API
  const loadWriteups = async () => {
    try {
      const response = await fetch('/api/newwriteups/', {
        credentials: 'include',
        headers: {
          'X-Ajax-Idle': '1'
        }
      })

      if (response.ok) {
        const data = await response.json()
        setWriteups(data)
      }
    } catch (err) {
      console.error('Failed to load new writeups:', err)
    }
  }

  // Every 5 minutes. Not for guests: they keep the list the page came with
  usePolling(loadWriteups, 300000, { isOpen: props.nodeletIsOpen, enabled: !props.user?.guest })

  const { ask, dialog } = useHideWriteup((node_id, notnew) =>
    setWriteups((list) => list.map((entry) => (entry.node_id === node_id ? { ...entry, notnew } : entry))))

  const filteredWriteups = writeups
    .filter((entry) => !entry.is_junk || !props.noJunk)
    .slice(0, props.limit)

  return (
    <NodeletContainer
      id={props.id}
      title="New Writeups"
      showNodelet={props.showNodelet}
      nodeletIsOpen={props.nodeletIsOpen}
    >
      <div className="newwriteups__filter">
        <NewWriteupsFilter
          limit={props.limit}
          newWriteupsChange={props.newWriteupsChange}
          noJunkChange={props.noJunkChange}
          noJunk={props.noJunk}
          user={props.user}
        />
      </div>

      {writeups.length === 0 ? (
        <div className="newwriteups-empty">
          No writeups yet
        </div>
      ) : (
        <ul className="infolist newwriteups__list">
          {filteredWriteups.map((entry) => (
            <WriteupEntry
              entry={entry}
              key={`nwe_${entry.node_id}`}
              mode="full"
              editor={props.user.editor}
              onHideWriteup={({ node_id, title, parent, author, notnew }) =>
                ask({ node_id, title: parent?.title || title, author: author?.title, notnew })}
            />
          ))}
        </ul>
      )}

      {dialog}

      <div className="nodeletfoot morelink newwriteups-footer">
        (<LinkNode type="superdoc" title="Writeups By Type" display="more" />)
      </div>
    </NodeletContainer>
  )
}

export default NewWriteups;
