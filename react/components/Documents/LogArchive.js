import React from 'react'
import LinkNode from '../LinkNode'
import { urlParams, hrefWithParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December']

/**
 * LogArchive - Displays monthly archives of day logs, dream logs, editor logs, and root logs.
 * Styles in CSS: .log-archive__*
 * The month is in ?m= and ?y=, this one unless given.
 */
const LogArchive = () => {
  const params = urlParams()
  const { data, error } = usePageData('/api/log_archive', { m: params.text('m'), y: params.text('y') })

  if (error) return <div className="log-archive"><p>{error}</p></div>
  if (!data) return <div className="log-archive"><Loading /></div>

  const { month, year, min_year, max_year, day_logs, dream_logs, editor_logs, root_logs } = data
  const [prev_month, prev_year] = month === 1 ? [12, year - 1] : [month - 1, year]
  const [next_month, next_year] = month === 12 ? [1, year + 1] : [month + 1, year]
  const years = Array.from({ length: max_year - min_year + 1 }, (_, i) => max_year - i)

  const handleSubmit = (e) => {
    e.preventDefault()
    const form = new FormData(e.target)
    window.location.href = hrefWithParams({ m: form.get('m'), y: form.get('y') })
  }

  const renderLogTable = (logs, title, emptyMessage) => {
    return (
      <>
        <tr>
          <th colSpan={3} className="log-archive__section-header">
            <h3 className="log-archive__section-title">{title}</h3>
          </th>
        </tr>
        {logs.length > 0 ? (
          <>
            <tr>
              <th className="log-archive__th">Title</th>
              <th className="log-archive__th">Author</th>
              <th className="log-archive__th log-archive__th--right">Create Time</th>
            </tr>
            {logs.map((log, idx) => (
              <tr key={log.writeup_id} className={idx % 2 === 1 ? 'log-archive__row--even' : 'log-archive__row--odd'}>
                <td className="log-archive__td">
                  <LinkNode nodeId={log.parent_id} title={log.parent_title} />{' '}
                  (<LinkNode nodeId={log.writeup_id} title={log.writeup_type} />)
                </td>
                <td className="log-archive__td">
                  <LinkNode nodeId={log.author_id} title={log.author_title} />
                </td>
                <td className="log-archive__td log-archive__td--right">
                  {log.createtime}
                </td>
              </tr>
            ))}
          </>
        ) : (
          <tr>
            <td colSpan={3} className="log-archive__td">
              <em>{emptyMessage}</em>
            </td>
          </tr>
        )}
      </>
    )
  }

  return (
    <div className="log-archive">
      {/* Month/Year selector form */}
      <form onSubmit={handleSubmit} className="log-archive__form">
        <div className="log-archive__form-center">
          <strong>Select Month and Year:</strong>{' '}
          <select
            name="m"
            defaultValue={month}
            className="log-archive__select"
          >
            {MONTHS.map((name, i) => (
              <option key={name} value={i + 1}>
                {name}
              </option>
            ))}
          </select>{' '}
          <select
            name="y"
            defaultValue={year}
            className="log-archive__select"
          >
            {years.map((y) => (
              <option key={y} value={y}>
                {y}
              </option>
            ))}
          </select>{' '}
          <button type="submit" className="log-archive__button">
            Get Logs
          </button>
          <div className="log-archive__nav-links">
            {prev_year >= min_year && (
              <a href={hrefWithParams({ m: prev_month, y: prev_year })}>
                &laquo; {MONTHS[prev_month - 1]} {prev_year}
              </a>
            )}
            {prev_year >= min_year && next_year <= max_year && ' - '}
            {next_year <= max_year && (
              <a href={hrefWithParams({ m: next_month, y: next_year })}>
                {MONTHS[next_month - 1]} {next_year} &raquo;
              </a>
            )}
          </div>
        </div>
      </form>

      {/* Explanation */}
      <p className="log-archive__note">
        <small>
          Writeups are displayed based on their titles, and are sorted by &quot;Create Time&quot;.
          <br />
          Titles and create times do not always match up (i.e., someone can post a daylog for
          &quot;February 28, {year - 10}&quot; today, and that daylog will be displayed in the
          February {year - 10} archive).
        </small>
      </p>

      {/* Log tables */}
      <table className="log-archive__table">
        <tbody>
          {renderLogTable(day_logs, 'Day Logs', 'No day logs found')}
          {dream_logs.length > 0 && renderLogTable(dream_logs, 'Dream Logs', '')}
          {renderLogTable(editor_logs, 'Editor Logs', 'No editor logs found')}
          {renderLogTable(root_logs, 'Root Logs', 'No root logs found')}
        </tbody>
      </table>
    </div>
  )
}

export default LogArchive
