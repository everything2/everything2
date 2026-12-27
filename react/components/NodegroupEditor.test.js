import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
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
