import React from 'react'
import LinkNode from '../LinkNode'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

/**
 * Your Insured Writeups - Shows writeups you've insured
 *
 * Staff only - the writeups this editor insured that are still insured (the "publish" table is the insurance ledger)
 */
const YourInsuredWriteups = () => {
  const { data, error } = usePageData('/api/your_insured_writeups')

  if (error) return <div className="document"><p>{error}</p></div>
  if (!data) return <div className="document"><Loading /></div>

  const { writeups } = data

  return (
    <div className="document">
      {writeups.length === 0 ? (
        <p><em>You have no insured writeups</em></p>
      ) : (
        <ol>
          {writeups.map((wu) => (
            <li key={wu.node_id}>
              <LinkNode nodeId={wu.node_id} title={wu.title} />
            </li>
          ))}
        </ol>
      )}

      <p className="your-insured-writeups__total">
        Total: {writeups.length} insured writeup{writeups.length !== 1 ? 's' : ''}
      </p>
    </div>
  )
}

export default YourInsuredWriteups
