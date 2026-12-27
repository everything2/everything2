import React from 'react'
import { render, screen, fireEvent, act } from '@testing-library/react'
import NodegroupEditor from './NodegroupEditor'
import { answerDialog } from '../test-utils'

describe('NodegroupEditor closing', () => {
  const nodegroup = {
    node_id: 60,
    title: 'Soups',
    group: [{ node_id: 1, title: 'Leek', type: 'e2node' }, { node_id: 2, title: 'Tomato', type: 'e2node' }],
  }
  const reorder = () => {
    const dataTransfer = { setData: () => {} }
    const [first, second] = document.querySelectorAll('[draggable="true"]')
    fireEvent.dragStart(first, { dataTransfer })
    fireEvent.dragOver(second, { dataTransfer })
    fireEvent.drop(second, { dataTransfer })
  }

  it('closes straight away when the order has not changed', () => {
    const onClose = jest.fn()
    render(<NodegroupEditor isOpen onClose={onClose} nodegroup={nodegroup} />)
    fireEvent.click(screen.getByText('Done'))
    expect(onClose).toHaveBeenCalledTimes(1)
  })

  it('asks first when it has', () => {
    const onClose = jest.fn()
    render(<NodegroupEditor isOpen onClose={onClose} nodegroup={nodegroup} />)
    reorder()
    fireEvent.click(screen.getByText('Done'))
    expect(screen.getByRole('dialog', { name: 'Unsaved Changes' })).toHaveTextContent('You have unsaved changes to the member order. Close anyway?')
    answerDialog('Cancel')
    expect(onClose).not.toHaveBeenCalled()
    expect(screen.getByText('Save Order')).toBeInTheDocument()

    fireEvent.click(screen.getByText('Done'))
    answerDialog('Close Anyway')
    expect(onClose).toHaveBeenCalledTimes(1)
  })
})

describe('NodegroupEditor order while members change', () => {
  const soup = (node_id, title) => ({ node_id, title, type: 'e2node' })
  const listed = () => [...document.querySelectorAll('[draggable="true"]')].map((row) => row.textContent.match(/Leek|Tomato|Miso/)[0])

  // The page behind takes each change, as Nodegroup.js does
  const Page = () => {
    const [group, setGroup] = React.useState([soup(1, 'Leek'), soup(2, 'Tomato')])
    return <NodegroupEditor isOpen onClose={() => {}} nodegroup={{ node_id: 60, title: 'Soups', group }} onUpdate={(data) => setGroup(data.group)} />
  }

  afterEach(() => { jest.useRealTimers(); delete global.fetch })

  it('keeps an order that is not saved yet when a member is added', async () => {
    jest.useFakeTimers()
    global.fetch = jest.fn(async (url) => ({
      ok: true,
      json: async () => (url.includes('node_search')
        ? { success: true, results: [soup(3, 'Miso')] }
        : { success: true, group: [soup(1, 'Leek'), soup(2, 'Tomato'), soup(3, 'Miso')] }),
    }))
    render(<Page />)
    const dataTransfer = { setData: () => {} }
    const [first, second] = document.querySelectorAll('[draggable="true"]')
    fireEvent.dragStart(first, { dataTransfer })
    fireEvent.dragOver(second, { dataTransfer })
    fireEvent.drop(second, { dataTransfer })
    expect(listed()).toEqual(['Tomato', 'Leek'])

    fireEvent.change(screen.getByPlaceholderText('Search for any node...'), { target: { value: 'miso' } })
    await act(async () => { await jest.advanceTimersByTimeAsync(1000) })
    await act(async () => { fireEvent.click(screen.getByText('Miso')) })
    expect(listed()).toEqual(['Tomato', 'Leek', 'Miso'])
    expect(screen.getByText('Save Order')).toBeInTheDocument()
  })
})
