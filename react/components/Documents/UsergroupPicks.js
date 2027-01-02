import React from 'react'
import WeblogViewer from '../Common/WeblogViewer'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

const introContent = (
  <>
    <p>Some of Everything2's usergroups keep lists of writeups and documents particularly
    relevant to the group in question. These are listed below.</p>
    <p>You can also keep tabs on these using the Usergroup Writeups nodelet.
    Find out more about these and other usergroups at{' '}
    <a href="/title/Usergroup+Lineup">Usergroup Lineup</a>.</p>
  </>
)

// ?view_weblog= opens one group's list
const UsergroupPicks = ({ user }) => {
  const { data, error } = usePageData('/api/usergrouppicks', { view_weblog: urlParams().text('view_weblog') })

  if (!data && !error) return <div className="weblog-viewer"><Loading /></div>

  // Viewer's admin flag now comes from the shared `user` prop (e2.user.admin),
  // not a duplicated contentData key (#4399). WeblogViewer reads data.isAdmin.
  const viewerData = { ...data, error, isAdmin: !!user?.admin }
  return (
    <WeblogViewer
      pageUrl="/title/Usergroup+Picks"
      backLinkText="[back to groups list]"
      introContent={introContent}
      data={viewerData}
      emptyGroupMessage="No entries found for this group."
    />
  )
}

export default UsergroupPicks
