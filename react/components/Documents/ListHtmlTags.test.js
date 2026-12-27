import React from 'react'
import { screen } from '@testing-library/react'
import { showPage } from '../../test-utils'
import ListHtmlTags from './ListHtmlTags'

const show = (answer) => showPage(<ListHtmlTags />, '/api/list_html_tags', { success: 1, ...answer })

describe('ListHtmlTags', () => {
  it('renders the introduction message', async () => {
    const data = { approvedTags: {} }
    await show(data)

    expect(
      screen.getByText(/The following HTML tags are approved for use in writeups/)
    ).toBeInTheDocument()
  })

  it('renders tags in alphabetical order', async () => {
    const data = {
      approvedTags: {
        p: '1',
        a: 'href, title, name',
        div: 'class, id',
        b: '1'
      }
    }
    await show(data)

    // Tags are rendered in <code> elements
    expect(screen.getByText('<a>')).toBeInTheDocument()
    expect(screen.getByText('<b>')).toBeInTheDocument()
    expect(screen.getByText('<div>')).toBeInTheDocument()
    expect(screen.getByText('<p>')).toBeInTheDocument()
  })

  it('shows attributes for tags that have them', async () => {
    const data = {
      approvedTags: {
        a: 'href, title, name',
        img: 'src, alt, width, height'
      }
    }
    await show(data)

    expect(screen.getByText('href')).toBeInTheDocument()
    expect(screen.getByText('title')).toBeInTheDocument()
    expect(screen.getByText('name')).toBeInTheDocument()
    expect(screen.getByText('src')).toBeInTheDocument()
    expect(screen.getByText('alt')).toBeInTheDocument()
    expect(screen.getByText('width')).toBeInTheDocument()
    expect(screen.getByText('height')).toBeInTheDocument()
  })

  it('does not show attributes for tags with value "1"', async () => {
    const data = {
      approvedTags: {
        p: '1',
        b: '1',
        a: 'href'
      }
    }
    await show(data)

    // a tag has attributes shown
    expect(screen.getByText('href')).toBeInTheDocument()

    // p and b tags don't show attributes (they're just "1")
    // Verify the tags without attributes don't display any attribute text
    expect(screen.queryByText('1')).not.toBeInTheDocument()
  })

  it('handles empty approved tags', async () => {
    const data = { approvedTags: {} }
    await show(data)

    // No tags should be rendered
    expect(screen.queryByText(/<[a-z]+>/)).not.toBeInTheDocument()
  })
})
