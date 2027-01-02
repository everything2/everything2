import React from 'react'
import NodeletContainer from '../NodeletContainer'
import LinkNode from '../LinkNode'
import WriteupEntry from '../WriteupEntry'
import ErrorNote from '../ErrorNote'
import { useLatestRequest } from '../../hooks/useLatestRequest'
import api from '../../utils/api'

const UsergroupWriteups = (props) => {
  // Hold the nodelet payload in state so a group switch can repaint in place
  // (see handleGroupChange) instead of reloading the whole page.
  const [data, setData] = React.useState(props.usergroupData)
  const [selectedGroup, setSelectedGroup] = React.useState(
    props.usergroupData?.currentGroup?.title || 'E2science'
  )
  const [switchError, setSwitchError] = React.useState(null)
  const begin = useLatestRequest()

  // Re-sync if the parent hands down fresh server-rendered data.
  React.useEffect(() => {
    setData(props.usergroupData)
    if (props.usergroupData?.currentGroup?.title) {
      setSelectedGroup(props.usergroupData.currentGroup.title)
    }
  }, [props.usergroupData])

  if (!data) {
    return (
      <NodeletContainer
        id={props.id}
      title="Usergroup Writeups"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        <p className="usergroup-writeups__empty">
          No usergroup data available
        </p>
      </NodeletContainer>
    )
  }

  const { currentGroup, writeups, availableGroups, isRestricted, isEditor } = data

  // Hide if restricted and user is not editor
  if (isRestricted && !isEditor) {
    return (
      <NodeletContainer
        id={props.id}
      title="Usergroup Writeups"
        showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}
      >
        <p className="usergroup-writeups__empty">
          This usergroup is restricted
        </p>
      </NodeletContainer>
    )
  }

  // Switching groups: show that group's writeups here, then keep it as the one to show on the
  // next page (nodeletusergroup). If they can't be loaded, the old group stays chosen.
  const handleGroupChange = async (e) => {
    const newGroup = e.target.value
    const group = (availableGroups || []).find((g) => g.title === newGroup)
    if (!group) return

    setSelectedGroup(newGroup)
    setSwitchError(null)

    const isLatest = begin()
    let json = {}
    try {
      json = await api.get(`/api/usergroups/${group.node_id}/writeups`)
    } catch (err) {
      console.error('Failed to load usergroup writeups:', err)
    }
    if (!isLatest()) return

    if (!json.usergroupData) {
      setSelectedGroup(currentGroup.title)
      setSwitchError(json.error || `The writeups of ${newGroup} could not be loaded`)
      return
    }
    setData(json.usergroupData)
    api.post('/api/preferences/set', { nodeletusergroup: newGroup }).catch(() => {})
  }

  return (
    <NodeletContainer id={props.id}
      title="Usergroup Writeups" showNodelet={props.showNodelet}
        nodeletIsOpen={props.nodeletIsOpen}>
      <p align="center" className="usergroup-writeups__header">
        <LinkNode nodeId={currentGroup.node_id} title={currentGroup.title} /> writeups
      </p>

      {writeups && writeups.length > 0 ? (
        <ul className="infolist usergroup-writeups__list">
          {writeups.map((writeup) => (
            <WriteupEntry
              key={`ugw_${writeup.node_id}`}
              entry={writeup}
              mode="full"
            />
          ))}
        </ul>
      ) : (
        <p className="usergroup-writeups__no-writeups">No writeups available</p>
      )}

      <ErrorNote>{switchError}</ErrorNote>

      {availableGroups && availableGroups.length > 0 && (
        <div className="usergroup-writeups__form">
          <select
            name="newusergroup"
            aria-label="Show writeups from usergroup"
            value={selectedGroup}
            onChange={handleGroupChange}
            className="usergroup-writeups__select"
          >
            {availableGroups.map((group) => (
              <option key={group.node_id} value={group.title}>
                {group.title}
              </option>
            ))}
          </select>
        </div>
      )}
    </NodeletContainer>
  )
}

export default UsergroupWriteups
