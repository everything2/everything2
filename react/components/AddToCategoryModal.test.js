import React from 'react'
import { render, screen } from '@testing-library/react'
import '@testing-library/jest-dom'
import { canAddToCategories, AddToCategoryButton } from './AddToCategoryModal'

// The rule the API enforces (Application::can_add_to_categories, #4872):
// signed in, and Level 2 or an editor.
describe('canAddToCategories', () => {
  test.each([
    ['nobody', undefined, false],
    ['a guest', { guest: true, level: 9 }, false],
    ['a guest (is_guest)', { is_guest: true, level: 9 }, false],
    ['level 0', { level: 0 }, false],
    ['level 1', { level: 1 }, false],
    ['level 2', { level: 2 }, true],
    ['level 12', { level: 12 }, true],
    ['an editor at level 0', { level: 0, editor: true }, true],
    ['an editor (is_editor) at level 1', { level: 1, is_editor: true }, true],
  ])('%s → %s', (_, user, expected) => {
    expect(canAddToCategories(user)).toBe(expected)
  })
})

describe('AddToCategoryButton', () => {
  it('shows for a Level 2 member', () => {
    render(<AddToCategoryButton nodeId={1} nodeTitle="x" nodeType="e2node" user={{ level: 2 }} />)
    expect(screen.getByTitle('Add to category')).toBeInTheDocument()
  })
  it('is hidden below Level 2', () => {
    render(<AddToCategoryButton nodeId={1} nodeTitle="x" nodeType="e2node" user={{ level: 1 }} />)
    expect(screen.queryByTitle('Add to category')).not.toBeInTheDocument()
  })
})
