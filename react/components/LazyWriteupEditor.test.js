import React from 'react'
import { render, screen, fireEvent, act, configure } from '@testing-library/react'

configure({ asyncUtilTimeout: 4000 }) // looking elements up by role is slow on a busy machine

/**
 * The writeup editor is downloaded when it's needed (#4608). Each test starts with it not
 * downloaded yet, and answers for the network: mockDownload() gives the editor or fails.
 */
let mockDownload
jest.mock('./InlineWriteupEditor', () => {
  const editor = mockDownload()
  return { __esModule: true, default: editor }
})
jest.mock('../utils/reportClientError', () => ({ reportClientError: jest.fn() }))

const FakeEditor = ({ e2nodeTitle, initialContent }) => (
  <textarea aria-label={`editor for ${e2nodeTitle}`} defaultValue={initialContent} />
)

const props = { e2nodeId: 5, e2nodeTitle: 'Tea', initialContent: 'Best with [milk].\n\nOr not.', draftId: 9 }

let LazyWriteupEditor
let PreloadWriteupEditor
let reportClientError

beforeEach(() => {
  mockDownload = jest.fn(() => FakeEditor)
  localStorage.clear()
  jest.resetModules()
  jest.doMock('react', () => React) // the same React as the test's own, or hooks don't work
  ;({ default: LazyWriteupEditor, PreloadWriteupEditor } = require('./LazyWriteupEditor'))
  ;({ reportClientError } = require('../utils/reportClientError'))
})

const editor = () => screen.queryByLabelText('editor for Tea')

describe('LazyWriteupEditor', () => {
  it('shows what is about to be edited while the editor downloads, then the editor', async () => {
    const { container } = render(<LazyWriteupEditor {...props} />)

    expect(editor()).toBeNull()
    expect(screen.getByRole('status')).toHaveTextContent('Loading the editor')
    expect(screen.getByText('Continue your draft')).toBeInTheDocument()
    expect(container.querySelector('.inline-editor-loading__text a')).toHaveTextContent('milk')
    expect(container.querySelectorAll('.inline-editor-loading__text p')).toHaveLength(2)

    expect(await screen.findByLabelText('editor for Tea')).toHaveValue(props.initialContent)
    expect(container.querySelector('.inline-editor-loading')).toBeNull()
  })

  it.each(['rich', 'html'])('takes no typing before the editor is there (%s mode)', async (mode) => {
    localStorage.setItem('e2_editor_mode', mode)
    const { container } = render(<LazyWriteupEditor {...props} />)

    expect(container.querySelector('textarea') !== null).toBe(mode === 'html')
    container.querySelectorAll('input, select, textarea, button').forEach((control) => expect(control).toBeDisabled())
    expect(container.querySelector('[contenteditable]')).toBeNull()
    await screen.findByLabelText('editor for Tea')
  })

  it('says so when the download fails, keeps the text on screen, and tries again when asked', async () => {
    mockDownload.mockImplementationOnce(() => { throw new Error('Loading chunk writeup-editor failed.') })
    const { container } = render(<LazyWriteupEditor {...props} />)

    expect(await screen.findByRole('alert')).toHaveTextContent("The editor couldn't be loaded. Check your connection and try again.")
    expect(container.querySelector('.inline-editor-loading__text')).toHaveTextContent('Best with milk.')
    expect(reportClientError).toHaveBeenCalledWith('network_error', 'Loading chunk writeup-editor failed.',
      { action: 'loading the writeup editor' }, expect.any(String))

    fireEvent.click(screen.getByRole('button', { name: 'Try again' }))
    expect(await screen.findByLabelText('editor for Tea')).toBeInTheDocument()
    expect(screen.queryByRole('alert')).toBeNull()
  })

  it('can fail twice', async () => {
    const fail = () => { throw new Error('offline') }
    mockDownload.mockImplementationOnce(fail).mockImplementationOnce(fail)
    render(<LazyWriteupEditor {...props} />)

    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }))
    expect(await screen.findByLabelText('editor for Tea')).toBeInTheDocument()
  })

  it('shows the editor at once when it was downloaded ahead', async () => {
    await act(async () => { render(<PreloadWriteupEditor />) })
    expect(mockDownload).toHaveBeenCalledTimes(1)

    render(<LazyWriteupEditor {...props} />)
    expect(editor()).toBeInTheDocument()
  })

  it('a download ahead that fails is quiet, and is tried again when the editor is opened', async () => {
    mockDownload.mockImplementationOnce(() => { throw new Error('offline') })
    await act(async () => { render(<PreloadWriteupEditor />) })
    expect(screen.queryByRole('alert')).toBeNull()
    expect(reportClientError).not.toHaveBeenCalled()

    render(<LazyWriteupEditor {...props} />)
    expect(await screen.findByLabelText('editor for Tea')).toBeInTheDocument()
  })

  it('an error inside the editor is not taken for a failed download', async () => {
    mockDownload.mockImplementation(() => () => { throw new Error('a bug in the editor') })
    const quiet = jest.spyOn(console, 'error').mockImplementation(() => {})
    const seen = []
    class Boundary extends React.Component {
      state = { failed: false }
      static getDerivedStateFromError() { return { failed: true } }
      componentDidCatch(error) { seen.push(error.message) }
      render() { return this.state.failed ? 'page error' : this.props.children }
    }
    render(<Boundary><LazyWriteupEditor {...props} /></Boundary>)

    expect(await screen.findByText('page error')).toBeInTheDocument()
    expect(seen).toEqual(['a bug in the editor'])
    quiet.mockRestore()
  })
})

describe('what the placeholder says is being written', () => {
  it.each([
    ['a new writeup', { draftId: null, initialContent: '' }, 'Add a Writeup'],
    ['their own writeup', { writeupId: 7, isOwnWriteup: true }, 'Editing your writeup'],
    ["someone's writeup", { writeupId: 7, writeupAuthor: 'alice' }, "Editing alice's writeup"],
    ["someone's draft", { draftAuthor: 'alice' }, "Editing alice's draft"]
  ])('%s', async (_, extra, heading) => {
    render(<LazyWriteupEditor {...props} {...extra} />)
    expect(screen.getByRole('heading', { name: heading })).toBeInTheDocument()
    await screen.findByLabelText('editor for Tea')
  })
})
