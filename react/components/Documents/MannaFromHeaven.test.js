import React from 'react'
import { render, screen } from '@testing-library/react'
import { mockApi, openAt } from '../../test-utils'
import MannaFromHeaven from './MannaFromHeaven'

// Mock LinkNode component
jest.mock('../LinkNode', () => {
  return function MockLinkNode({ title }) {
    return <span>{title}</span>
  }
})

afterEach(() => { delete global.fetch; openAt() })

// The page once it has loaded
const show = async (answer) => {
  const fetch = mockApi({ '/api/manna_from_heaven': answer })
  const view = render(<MannaFromHeaven />)
  await screen.findByText(/^Total writeups:/)
  return { ...view, fetch }
}

describe('MannaFromHeaven', () => {
  it('asks for the days in the address', async () => {
    openAt('?days=90')
    const { fetch } = await show(mockData)
    expect(fetch.mock.calls.map(([url]) => url)).toEqual(['/api/manna_from_heaven?days=90'])
  })

  it('shows a refusal', async () => {
    mockApi({ '/api/manna_from_heaven': { success: 0, error: 'Editors only' } })
    render(<MannaFromHeaven />)
    expect(await screen.findByText('Editors only')).toBeInTheDocument()
  })

  const mockData = {
    success: 1,
    numdays: 30,
    writeups: [
      { username: 'Alice', user_id: 1, count: 5 },
      { username: 'Bob', user_id: 2, count: 10 },
      { username: 'Charlie', user_id: 3, count: 3 }
    ]
  }

  it('leaves the title to the page header (#4743)', async () => {
    const { queryByText } = await show(mockData)
    expect(queryByText('Manna from Heaven')).not.toBeInTheDocument()
  })

  it('renders the time period description', async () => {
    const { getByText } = await show(mockData)
    expect(getByText(/over the last 30 days/)).toBeInTheDocument()
  })

  it('renders all user writeup counts', async () => {
    const { getByText } = await show(mockData)
    
    expect(getByText('Alice')).toBeInTheDocument()
    expect(getByText('Bob')).toBeInTheDocument()
    expect(getByText('Charlie')).toBeInTheDocument()
  })

  it('displays correct writeup counts', async () => {
    const { container } = await show(mockData)
    const rows = container.querySelectorAll('tbody tr')
    
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('5')
    expect(rows[1]).toHaveTextContent('10')
    expect(rows[2]).toHaveTextContent('3')
  })

  it('calculates and displays total writeups', async () => {
    const { getByText } = await show(mockData)
    
    // Total should be 5 + 10 + 3 = 18
    expect(getByText('Total writeups: 18')).toBeInTheDocument()
  })

  it('displays total in table footer', async () => {
    const { container } = await show(mockData)
    const footer = container.querySelector('tfoot tr')
    
    expect(footer).toHaveTextContent('Total')
    expect(footer).toHaveTextContent('18')
  })

  it('renders time period filter links', async () => {
    const { getByText } = await show(mockData)

    expect(getByText('7 days')).toHaveAttribute('href', '/title/Manna+from+heaven?days=7')
    expect(getByText('30 days')).toHaveAttribute('href', '/title/Manna+from+heaven?days=30')
    expect(getByText('90 days')).toHaveAttribute('href', '/title/Manna+from+heaven?days=90')
    expect(getByText('365 days')).toHaveAttribute('href', '/title/Manna+from+heaven?days=365')
  })

  it('renders table headers', async () => {
    const { getByText } = await show(mockData)
    
    expect(getByText('User')).toBeInTheDocument()
    expect(getByText('Writeups')).toBeInTheDocument()
  })

  it('handles empty writeups array', async () => {
    const emptyData = { success: 1, numdays: 30, writeups: [] }
    const { getByText, container } = await show(emptyData)
    
    // Should still render the intro
    expect(getByText(/over the last 30 days/)).toBeInTheDocument()

    // Total should be 0
    expect(getByText('Total writeups: 0')).toBeInTheDocument()
    
    // No data rows
    const rows = container.querySelectorAll('tbody tr')
    expect(rows).toHaveLength(0)
  })

  it('displays different time periods correctly', async () => {
    const data90Days = { ...mockData, numdays: 90 }
    const { getByText } = await show(data90Days)
    
    expect(getByText(/over the last 90 days/)).toBeInTheDocument()
  })
})
