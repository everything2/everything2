import React, { useState, useRef } from 'react';
import AdminCreateNodeLink from '../AdminCreateNodeLink';
import { decodeHtmlEntities } from '../../utils/textUtils';
import { InContentAd } from '../Layout/GoogleAds';
import { usePageData } from '../../hooks/usePageData';

// Show an ad every N items in the findings list (for guests only)
const AD_INTERVAL = 4;

const Findings = ({ data, user }) => {
  const { no_search_term, message, search_term, search_was_node_id, lastnode_id, ask_for_results } = data;
  const isGuest = !!user?.guest;

  // A guest's page comes without the results (Everything::Page::findings says why). This is the same page's data with them.
  const answer = usePageData(ask_for_results ? '/api/pagestate' : null, { title: 'Findings:', type: 'superdoc', node: search_term, searchy: 1 });
  const results = ask_for_results ? answer.data?.contentData : data;
  const findings = results?.findings || [];

  const [searchValue, setSearchValue] = useState(search_term || '');
  const [soundex, setSoundex] = useState(false);
  const [matchAll, setMatchAll] = useState(false);
  const createInputRef = useRef(null);

  // Create via the generic node API (was op=new). #4340 Phase 2.
  const handleCreate = async (type) => {
    const title = (createInputRef.current?.value || '').trim();
    if (!title) {
      return;
    }
    try {
      const res = await fetch('/api/node/create', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        body: JSON.stringify({ type, title }),
      });
      const result = res.ok ? await res.json() : null;
      if (result && result.success && result.node_id) {
        window.location.href = `/node/${result.node_id}`;
      }
    } catch (err) {
      // Network error; leave the form in place so the user can retry.
    }
  };

  if (no_search_term) {
    return (
      <div className="findings-container">
        <p className="findings-message">{message}</p>
        <p>
          <a href="/?node=Random%20Nodes">Visit Random Nodes</a>
        </p>
      </div>
    );
  }

  const term = search_was_node_id ? `node ID ${search_term}` : `"${search_term}"`;
  let heading = `We couldn't find anything for ${term}.`;
  if (findings.length > 0) heading = `Here's the stuff we found when you searched for "${search_term}"`;
  else if (!results) heading = answer.error ? `We couldn't look for ${term} just now. Please try again.` : `Looking for ${term}...`;

  return (
    <div className="findings-container">
      <p className="findings-header" role="status">
        {heading}
      </p>

      <ul className="findings-list">
        {findings.map((finding, index) => (
          <React.Fragment key={finding.node_id}>
            <li
              className={finding.is_nodeshell ? 'findings-item findings-item--nodeshell' : 'findings-item'}
            >
              <a href={`/?node_id=${finding.node_id}${isGuest ? '&lastnode_id=0' : `&lastnode_id=${lastnode_id}`}`}>
                {finding.title}
              </a>
              {finding.type !== 'e2node' && <span> ({finding.type})</span>}
              {finding.writeup_count > 1 && <span> ({finding.writeup_count} entries)</span>}
              {finding.excerpt && (
                <a
                  href={`/?node_id=${finding.node_id}${isGuest ? '&lastnode_id=0' : `&lastnode_id=${lastnode_id}`}`}
                  className="findings-excerpt-link"
                >
                  <p className="findings-excerpt">{decodeHtmlEntities(finding.excerpt)}</p>
                </a>
              )}
            </li>
            {/* Show ad every AD_INTERVAL items for guests */}
            {isGuest && (index + 1) % AD_INTERVAL === 0 && index < findings.length - 1 && (
              <li className="findings-ad-item">
                <InContentAd show={true} />
              </li>
            )}
          </React.Fragment>
        ))}
      </ul>

      {/* Create new node form */}
      <div className="findings-create-section">
        <p>
          {isGuest
            ? "Since we didn't find what you were looking for, you can search again:"
            : "Since we didn't find what you were looking for, you can search again, or create a new draft or e2node (page):"}
        </p>

        {/* Search again form */}
        <form method="get" action="/" className="findings-form">
          <fieldset className="findings-fieldset">
            <legend>Search again</legend>
            <div className="findings-input-row">
              <input
                type="text"
                name="node"
                value={searchValue}
                onChange={(e) => setSearchValue(e.target.value)}
                maxLength="100"
                className="findings-text-input"
              />
              <input type="hidden" name="lastnode_id" value={lastnode_id} />
              <button type="submit" name="searchy" value="search" className="findings-button">
                search
              </button>
            </div>
            <div className="findings-checkbox-row">
              <label className="findings-checkbox">
                <input
                  type="checkbox"
                  name="soundex"
                  value="1"
                  checked={soundex}
                  onChange={(e) => setSoundex(e.target.checked)}
                />
                {' '}Near Matches{' '}
              </label>
              <label className="findings-checkbox">
                <input
                  type="checkbox"
                  name="match_all"
                  value="1"
                  checked={matchAll}
                  onChange={(e) => setMatchAll(e.target.checked)}
                />
                {' '}Ignore Exact
              </label>
            </div>
          </fieldset>
        </form>

        {/* Create new form - only for logged-in users */}
        {!isGuest && (
          <form className="findings-form" onSubmit={(e) => e.preventDefault()}>
            <fieldset className="findings-fieldset">
              <legend>Create new...</legend>
              <small>You can correct the spelling or capitalization here.</small>
              <div className="findings-input-row">
                <input
                  type="text"
                  name="node"
                  defaultValue={search_term}
                  maxLength="100"
                  className="findings-text-input"
                  ref={createInputRef}
                />
              </div>
              <div className="findings-button-row">
                <button type="button" onClick={() => handleCreate('draft')} className="findings-button">
                  New draft
                </button>
                <button type="button" onClick={() => handleCreate('e2node')} className="findings-button">
                  New node
                </button>
              </div>
            </fieldset>
          </form>
        )}

        <AdminCreateNodeLink user={user} searchTerm={search_term} />

        {/* Full text search link */}
        <p className="findings-fulltext-search">
          <a href={`/node/superdoc/E2+Full+Text+Search?q=${encodeURIComponent(search_term)}`}>
            Do a full text search for "{search_term}"
          </a>
        </p>
      </div>
    </div>
  );
};

export default Findings;
