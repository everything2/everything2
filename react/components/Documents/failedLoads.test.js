import React from 'react'
import { render, screen } from '@testing-library/react'
import EditorEndorsements from './EditorEndorsements'
import EverythingDataPages from './EverythingDataPages'
import EverythingDocumentDirectory from './EverythingDocumentDirectory'
import EverythingSRichestNoders from './EverythingSRichestNoders'
import EverythingStatistics from './EverythingStatistics'
import EverythingsBestUsers from './EverythingsBestUsers'
import EverythingsBestWriteups from './EverythingsBestWriteups'
import EverythingsBiggestStars from './EverythingsBiggestStars'
import LevelDistribution from './LevelDistribution'
import NodeList from './NodeList'
import NodesOfTheYear from './NodesOfTheYear'
import PopularRegistries from './PopularRegistries'
import RecentRegistryEntries from './RecentRegistryEntries'
import RegistryInformation from './RegistryInformation'
import TheRegistries from './TheRegistries'
import UserStatistics from './UserStatistics'
import WriteupsByType from './WriteupsByType'

// A page whose data can't be loaded says so, rather than looking as if there was nothing to show
const PAGES = {
  EditorEndorsements, EverythingDataPages, EverythingDocumentDirectory, EverythingSRichestNoders,
  EverythingStatistics, EverythingsBestUsers, EverythingsBestWriteups, EverythingsBiggestStars, LevelDistribution,
  NodeList, NodesOfTheYear, PopularRegistries, RecentRegistryEntries, RegistryInformation, TheRegistries,
  UserStatistics, WriteupsByType
}

afterEach(() => { delete global.fetch })

describe.each(Object.entries(PAGES))('%s', (name, Page) => {
  it('says that it could not load', async () => {
    global.fetch = jest.fn(() => Promise.reject(new Error('offline')))
    render(<Page data={{ type: 'e2n' }} user={{}} e2={{}} />)
    expect(await screen.findByRole('alert')).toHaveTextContent('Could not load this page. Please try again.')
    expect(screen.queryByText(/restricted to administrators|Loading/)).toBeNull()
  })
})

it.each([EverythingStatistics, UserStatistics, EverythingSRichestNoders])('an administrators\' page says who it is for', async (Page) => {
  global.fetch = jest.fn(async () => ({ json: async () => ({ success: 0, state: 'permission' }) }))
  render(<Page />)
  expect(await screen.findByRole('alert')).toHaveTextContent('This page is restricted to administrators.')
})
