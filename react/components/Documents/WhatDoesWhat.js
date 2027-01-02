import React from 'react'
import LinkNode from '../LinkNode'
import ParseLinks from '../ParseLinks'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * What Does What - Staff page listing superdocs and their documentation
 *
 * Lists all superdocs and oppressor_superdocs with their documentation descriptions, and for
 * admins the restricted_superdocs and settings too.
 */
const WhatDoesWhat = ({ user }) => {
  const { data, error } = usePageData('/api/what_does_what')
  const isAdmin = !!user?.admin

  if (error) return <div className="error">{error}</div>
  if (!data) return <div className="what-does-what"><Loading /></div>

  const { sections, mainDocSettingId } = data

  return (
    <div className="what-does-what">
      {mainDocSettingId && isAdmin && (
        <p className="what-does-what__edit-link">
          <LinkNode
            id={mainDocSettingId}
            display="edit/add documentation"
            params={{ displaytype: 'edit' }}
          />
        </p>
      )}

      {sections.map((section) => (
        <div key={section.type}>
          <h2>
            {section.type}
            {isAdmin && section.docSettingId && (
              <>
                {' - '}
                <LinkNode
                  id={section.docSettingId}
                  display="edit documentation"
                />
              </>
            )}
          </h2>

          <table>
            <tbody>
              {section.nodes.map((node, idx) => (
                <tr key={node.node_id} className={idx % 2 === 0 ? 'oddrow' : ''}>
                  <td>
                    <small>
                      <strong>
                        <LinkNode id={node.node_id} display={node.title} />
                      </strong>
                    </small>
                  </td>
                  <td>
                    <small>({node.node_id})</small>
                  </td>
                  <td>
                    {node.documentation ? <ParseLinks text={node.documentation} /> : <em>none</em>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <br />
        </div>
      ))}
    </div>
  )
}

export default WhatDoesWhat
