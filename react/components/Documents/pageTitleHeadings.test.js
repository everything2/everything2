import React from 'react'
import { render } from '@testing-library/react'

// Each page shows its title once (#4743). The page header (Layout/PageHeader.js) renders the
// page's only <h1>; a page component renders no <h1> of its own and no heading that repeats the
// page title. Rendered against the captured pagestate payloads; tests/e2e/page-title-headings.spec.js
// checks the same pages in the browser.

jest.mock('../LinkNode', () => ({ title, display }) => <a>{display || title}</a>)

const PAGES = [
  ['CostumeRemover', 'costume_remover'],
  ['Dbtable', 'dbtable'],
  ['Datastash', 'datastash'],
  ['EditWeblogMenu', 'edit_weblog_menu'],
  ['NodeBackup', 'node_backup'],
  ['EverythingQuoteServer', 'everything_quote_server'],
  ['E2client', 'e2client'],
  ['Debatecomment', 'debatecomment'],
  ['DebatecommentEdit', 'debatecommentEdit'],
  ['Collaboration', 'collaboration'],
  ['EverythingPollArchive', 'everything_poll_archive'],
  ['UserSearch', 'everything_user_search'],
  ['DrNatesSecretLab', 'dr_nate_s_secret_lab'],
  ['E2GiftShop', 'e2_gift_shop'],
  ['QuickRename', 'quick_rename'],
  ['EverythingPollCreator', 'everything_poll_creator'],
  ['NewUserImages', 'new_user_images'],
  ['EverythingPollDirectory', 'everything_poll_directory'],
  ['SanctifyUser', 'sanctify_user'],
  ['SQLPrompt', 'sql_prompt'],
  ['UserEditVars', 'user_editvars'],
  ['UserEdit', 'user_edit'],
  ['RecalculateXp', 'recalculate_xp'],
  ['RecalculatedUsers', 'recalculated_users'],
  ['VotingExperienceSystem', 'voting_experience_system'],
  ['Settings', 'settings'],
  ['TopicArchive', 'topic_archive'],
  ['UsergroupPicks', 'usergroup_picks'],
  ['NewsArchives', 'news_archives'],
  ['RecentNodeNotes', 'recent_node_notes'],
  ['ShowUserVars', 'show_user_vars'],
  ['AltarOfSacrifice', 'altar_of_sacrifice'],
  ['BlindVotingBooth', 'blind_voting_booth'],
  ['MacroFaq', 'macro_faq'],
  ['ServerTelemetry', 'server_telemetry'],
  ['EdevDocumentationIndex', 'edev_documentation_index'],
  ['NoteletEditor', 'notelet_editor'],
]

const norm = (s) => s.replace(/\s+/g, ' ').trim().toLowerCase()

beforeEach(() => { global.fetch = jest.fn(() => new Promise(() => {})) })
afterEach(() => { delete global.fetch })

describe('pages leave their title to the page header (#4743)', () => {
  it.each(PAGES)('%s', (component, fixtureName) => {
    const Page = require(`./${component}`).default
    const fixture = require(`../../__fixtures__/pagestate/${fixtureName}.json`)
    const { container } = render(
      <Page data={fixture.contentData} e2={fixture} user={fixture.user || {}} />
    )
    expect(container.querySelector('h1')).toBeNull()
    const title = norm(fixture.title || fixture.node?.title || '')
    const headings = [...container.querySelectorAll('h2, h3, h4')].map((h) => norm(h.textContent))
    expect(title).not.toBe('')
    expect(headings).not.toContain(title)
  })
})
