import React, { useEffect, useState } from 'react'
import { urlParams, hrefWithParams, pushParams, onUrlChange } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * TheNodeCrypt - View deleted nodes in the tomb
 *
 * Admin tool for viewing nodes stored in the tomb table after deletion.
 * Allows viewing details (?opencoffin=) and provides resurrection links.
 * The list comes a page at a time (?startat=), and can be narrowed to titles with some text in them (?find=).
 * Styles are in CSS classes (node-crypt__*)
 */
const whatIsAsked = () => {
  const params = urlParams()
  return { opencoffin: params.text('opencoffin'), find: params.text('find'), startat: params.number('startat', 0, { min: 1 }) || '' }
}

const TheNodeCrypt = () => {
  const [asked, setAsked] = useState(whatIsAsked)
  const [find, setFind] = useState(asked.find)
  const { data, error } = usePageData('/api/the_node_crypt', asked)
  const {
    items = [],
    count = 0,
    startat = 0,
    page_size = 100,
    viewing_coffin,
    coffin_id,
    is_resurrected,
    existing_title,
    lab_id,
    resurrect_refusal,
    fields = [],
    field_count = 0
  } = data || {}

  useEffect(() => onUrlChange(() => {
    const now = whatIsAsked()
    setAsked(now)
    setFind(now.find)
  }), [])

  const search = (e) => {
    e.preventDefault()
    pushParams({ find: find.trim(), startat: null })
    setAsked(whatIsAsked())
  }

  if (error) {
    return <div className="error-message">{error}</div>
  }
  if (!data) {
    return <div className="node-crypt"><Loading /></div>
  }

  // Viewing a specific coffin (deleted node details)
  if (Boolean(viewing_coffin)) {
    return (
      <div className="node-crypt coffin-view">
        <h2 className="node-crypt__heading">
          <a href={hrefWithParams({ opencoffin: null })}>close the coffin</a>
        </h2>

        {Boolean(is_resurrected) && (
          <>
            <h2 className="node-crypt__heading node-crypt__heading--success">
              This node has already been resurrected!
            </h2>
            <p className="node-crypt__text-center">
              View it here: <a href={`/?node_id=${coffin_id}`}>{existing_title}</a>
            </p>
          </>
        )}

        {!Boolean(is_resurrected) && resurrect_refusal && (
          <p className="node-crypt__refusal">
            This node can&apos;t be resurrected. {resurrect_refusal}
          </p>
        )}

        {!Boolean(is_resurrected) && !resurrect_refusal && lab_id && (
          <h2 className="node-crypt__heading">
            <a href={`/?node_id=${lab_id}&olde2nodeid=${coffin_id}`}>RESURRECT</a>
          </h2>
        )}

        <p>items: {field_count}</p>

        <table className="node-crypt__coffin-table">
          <thead>
            <tr>
              <th className="node-crypt__coffin-th">Field</th>
              <th className="node-crypt__coffin-th">Value</th>
            </tr>
          </thead>
          <tbody>
            {fields.map((field) => (
              <tr key={field.key}>
                <td className="node-crypt__coffin-td">
                  <strong>{field.key}</strong>
                </td>
                <td className="node-crypt__coffin-td--value">
                  {Boolean(field.is_node_id) ? (
                    <a href={`/?node_id=${field.value}`}>{field.resolved_title || field.value}</a>
                  ) : (
                    field.value
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    )
  }

  // List view
  const next = startat + page_size
  const pages = (startat > 0 || next < count) && (
    <p className="node-crypt__pages">
      {startat > 0 && (
        <a href={hrefWithParams({ startat: Math.max(0, startat - page_size) || null })}>&larr; Previous</a>
      )}
      <span>{items.length > 0 ? `${startat + 1}-${startat + items.length} of ${count}` : `none past ${startat}`}</span>
      {next < count && <a href={hrefWithParams({ startat: next })}>Next &rarr;</a>}
    </p>
  )

  return (
    <div className="node-crypt list-view">
      <p>
        Here is where the nodes come to rest, after being skillfully slain by an
        editor or god. Tell them, if you believe this action was unjust... for
        nodes may live again.
      </p>

      <form className="node-crypt__find" onSubmit={search}>
        <label htmlFor="node-crypt-find">Title contains:</label>
        <input id="node-crypt-find" type="text" value={find} onChange={(e) => setFind(e.target.value)} />
        <button type="submit">Find</button>
      </form>

      {pages}
      <table className="node-crypt__list-table">
        <thead>
          <tr>
            <th className="node-crypt__list-th">Node Title</th>
            <th className="node-crypt__list-th">Type</th>
            <th className="node-crypt__list-th">Author</th>
            <th className="node-crypt__list-th">Killa</th>
          </tr>
        </thead>
        <tbody>
          {items.map((item) => (
            <tr key={item.node_id}>
              <td className="node-crypt__list-td">
                <a href={hrefWithParams({ opencoffin: item.node_id })}>{item.title}</a>
              </td>
              <td className="node-crypt__list-td">
                <a href={`/?node_id=${item.type_id}&lastnode_id=0`}>{item.type_title}</a>
              </td>
              <td className="node-crypt__list-td">
                {item.author_id ? (
                  <a href={`/?node_id=${item.author_id}&lastnode_id=0`}>{item.author_title}</a>
                ) : (
                  'none'
                )}
              </td>
              <td className="node-crypt__list-td">
                {item.killa_id ? (
                  <a href={`/?node_id=${item.killa_id}&lastnode_id=0`}>{item.killa_title}</a>
                ) : (
                  '—'
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>

      {pages}
      <p>number of items: {count}</p>
      <p className="node-crypt__text-right"><em>In pace requiescant.</em></p>
    </div>
  )
}

export default TheNodeCrypt
