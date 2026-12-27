import React from 'react'
import { showPage } from '../../test-utils'
import Nodeshells from './Nodeshells'

const show = (answer) => showPage(<Nodeshells />, '/api/nodeshells/recent', { success: 1, ...answer })

jest.mock('../LinkNode', () => {
  return function MockLinkNode({ title }) {
    return <span>{title}</span>
  }
})

describe('Nodeshells', () => {
  const mockData = {
    nodeshells: [
      { node_id: 1, title: 'Empty Node 1', createtime: '2025-11-20 10:00:00' },
      { node_id: 2, title: 'Empty Node 2', createtime: '2025-11-21 15:30:00' }
    ]
  }

  it('renders description', async () => {
    const { getByText } = await show(mockData)
    expect(getByText(/empty containers waiting for content/)).toBeInTheDocument()
  })

  it('renders all nodeshells', async () => {
    const { getByText } = await show(mockData)
    expect(getByText('Empty Node 1')).toBeInTheDocument()
    expect(getByText('Empty Node 2')).toBeInTheDocument()
  })

  it('displays count', async () => {
    const { getByText } = await show(mockData)
    expect(getByText('2 nodeshells found')).toBeInTheDocument()
  })

  it('handles singular count', async () => {
    const singleData = { nodeshells: [mockData.nodeshells[0]] }
    const { getByText } = await show(singleData)
    expect(getByText('1 nodeshell found')).toBeInTheDocument()
  })

  it('handles empty nodeshells array', async () => {
    const emptyData = { nodeshells: [] }
    const { getByText } = await show(emptyData)
    expect(getByText(/No recent nodeshells found/)).toBeInTheDocument()
  })

  it('renders call to action', async () => {
    const { getByText } = await show(mockData)
    expect(getByText(/Fill a nodeshell!/)).toBeInTheDocument()
  })
})
