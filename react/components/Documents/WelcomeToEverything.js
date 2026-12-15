import React from 'react'
import ContentItem from './ContentItem'
import NewWriteupsCard from '../NewWriteupsCard'

/**
 * WelcomeToEverything - Main page content for logged-in users
 *
 * One layout for every width; the CSS adapts it to the space it gets
 * (`.welcome-container` is a size container, so the sidebar counts):
 *   - New Writeups across the full width (its list flows into columns)
 *   - Cream of the Cool in the wide column, with Logs / Cool User Picks! /
 *     Staff Picks stacked in a narrow rail beside it. With no Cream of the
 *     Cool the rail cards sit side by side across the full width instead.
 *   - News for Noders across the full width
 * Narrow containers (phones, or a squeezed main column) stack everything.
 */
const WelcomeToEverything = ({ data, e2 }) => {
  const {
    is_guest = false,
    daylogs = [],
    coolnodes = [],
    staffpicks = [],
    creamofthecool = [],
    news = []
  } = data || {}

  // Get new writeups from e2 global state (always loaded for all users)
  const newwriteups = e2?.newWriteups || []

  const hasFeature = creamofthecool.length > 0
  const layoutClass = hasFeature ? 'welcome-layout' : 'welcome-layout welcome-layout--rail-only'

  return (
    <div id="welcomecontent" className="welcome-container">
      <div className="welcome-message">
        Everything2 is a collection of user-submitted writings about
        more or less everything. Spend some time looking around and reading, or{' '}
        <a href="/title/Everything2%20Help" className="welcome-link">learn how to contribute</a>.
      </div>

      {newwriteups.length > 0 && (
        <NewWriteupsCard writeups={newwriteups} limit={10} />
      )}

      <div className={layoutClass}>
        <div className="welcome-rail">
          <WelcomeLinkCard
            title="Logs"
            items={daylogs.map((log) => ({
              key: log.title,
              href: `/title/${encodeURIComponent(log.title)}`,
              text: log.display
            }))}
          />

          <WelcomeLinkCard
            title="Cool User Picks!"
            moreHref="/title/Cool%20Archive"
            items={coolnodes.map((node) => ({
              key: node.node_id,
              href: `/node/${node.node_id}?lastnode_id=0`,
              text: node.title || `node_id: ${node.node_id}`
            }))}
          />

          {!is_guest && (
            <WelcomeLinkCard
              title="Staff Picks"
              moreHref="/title/Page%20of%20Cool"
              items={staffpicks.map((pick) => ({
                key: pick.node_id,
                href: `/node/${pick.node_id}?lastnode_id=0`,
                text: pick.title
              }))}
            />
          )}
        </div>

        {hasFeature && (
          <div className="welcome-feature welcome-section">
            <h3 className="welcome-section-title">
              <a href="/title/Cool%20Archive">
                Cream of the Cool
              </a>
            </h3>
            <div id="cotc">
              {creamofthecool.map((item, index) => (
                <ContentItem
                  key={item.node_id || index}
                  item={item}
                  showType={true}
                  showByline={true}
                  maxLength={512}
                />
              ))}
            </div>
          </div>
        )}
      </div>

      {!is_guest && news.length > 0 && (
        <div className="welcome-news-section">
          <h2 className="welcome-news-title">
            <a href="/title/News%20for%20Noders.%20Stuff%20that%20matters.">
              News for Noders
            </a>
          </h2>
          <div className="weblog">
            {news.map((item, index) => (
              <ContentItem
                key={item.node_id || index}
                item={item}
                showTitle={true}
                showByline={true}
                showDate={true}
                showLinkedBy={true}
                showContent={true}
              />
            ))}
          </div>
        </div>
      )}
    </div>
  )
}

/**
 * WelcomeLinkCard - a titled card holding a plain list of links, with an
 * optional "more" link underneath. Renders nothing for an empty list.
 */
const WelcomeLinkCard = ({ title, items, moreHref }) => {
  if (!items || items.length === 0) return null

  return (
    <div className="welcome-card">
      <h3 className="welcome-card-header">{title}</h3>
      <div className="welcome-card-body">
        <ul className="welcome-link-list">
          {items.map((item, index) => (
            <li key={item.key || index} className="welcome-link-item">
              <a href={item.href} className="welcome-link">{item.text}</a>
            </li>
          ))}
        </ul>
        {moreHref && (
          <div className="welcome-more-link">
            <a href={moreHref}>more →</a>
          </div>
        )}
      </div>
    </div>
  )
}

export default WelcomeToEverything
