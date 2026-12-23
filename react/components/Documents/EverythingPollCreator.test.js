import React from 'react'
import { render, screen, fireEvent, waitFor } from '@testing-library/react'
import EverythingPollCreator from './EverythingPollCreator'
import fixture from '../../__fixtures__/pagestate/everything_poll_creator.json'
// Fixture-backed coverage (PageState 2a, #4255): real normalized /api/pagestate payload,
// pinning the int-typed contract (#4152/#4108).
describe('EverythingPollCreator (real pagestate fixture)', () => {
  it('mounts against the captured payload', () => {
    const { container } = render(<EverythingPollCreator data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    expect(container).toBeTruthy()
  })
  it('fixture has integer node_ids, never strings (#4152)', () => {
    expect(JSON.stringify(fixture).match(/"node_id":"\d/g)).toBeNull()
  })
  it('no React key warnings', () => {
    const errs = []
    const spy = jest.spyOn(console, 'error').mockImplementation((...a) => errs.push(a.join(' ')))
    render(<EverythingPollCreator data={fixture.contentData} e2={fixture} user={fixture.user || {}} />)
    spy.mockRestore()
    expect(errs.filter((x) => /unique "key"|each child in a list/i.test(x))).toEqual([])
  })
})

// POST /api/poll_creator/create (Everything::API::poll_creator::create_poll).
describe('EverythingPollCreator submission', () => {
  const reply = (body) => ({ ok: true, status: 200, json: async () => body })
  const created = reply({
    success: 1,
    poll_id: 777,
    poll_title: 'Best drink',
    message: 'Poll created successfully. It will appear in the poll queue.',
  })
  const data = { type: 'everything_poll_creator' }
  const titleBox = () => screen.getByPlaceholderText(/unique, descriptive title/i)
  const questionBox = () => screen.getByPlaceholderText(/what question/i)
  const optionBoxes = () => screen.getAllByPlaceholderText(/^Option \d+\.\.\.$/)
  const type = (box, value) => fireEvent.change(box, { target: { value } })
  const button = () => screen.getByRole('button', { name: 'Create Poll' })
  const fill = ({ title = 'Best drink', question = 'Which one?', options = ['Tea', 'Coffee'] } = {}) => {
    type(titleBox(), title)
    type(questionBox(), question)
    options.forEach((o, i) => type(optionBoxes()[i], o))
  }

  beforeEach(() => { global.fetch = jest.fn() })
  afterEach(() => { delete global.fetch })

  it('sends the poll without its empty options, links it and clears the form', async () => {
    global.fetch.mockResolvedValue(created)
    render(<EverythingPollCreator data={data} />)
    fill({ title: ' Best drink ', question: ' Which one? ', options: ['Tea', '  ', 'Coffee'] })
    fireEvent.click(button())

    expect(await screen.findByRole('link', { name: '"Best drink"' })).toHaveAttribute('href', '/node/777')
    const [url, opts] = global.fetch.mock.calls[0]
    expect(url).toBe('/api/poll_creator/create')
    expect(opts.method).toBe('POST')
    // "None of the above" is added by the server
    expect(JSON.parse(opts.body)).toEqual({ title: 'Best drink', question: 'Which one?', options: ['Tea', 'Coffee'] })
    expect(titleBox()).toHaveValue('')
    expect(questionBox()).toHaveValue('')
    expect(optionBoxes().map((b) => b.value)).toEqual(['', '', '', ''])
  })

  it('adds options up to twelve, and sends what is left after removing one', async () => {
    global.fetch.mockResolvedValue(created)
    render(<EverythingPollCreator data={data} />)
    for (let n = 4; n < 12; n++) {
      fireEvent.click(screen.getByRole('button', { name: `+ Add Another Option (${n}/12)` }))
    }
    expect(optionBoxes()).toHaveLength(12)
    expect(screen.queryByRole('button', { name: /add another option/i })).toBeNull()

    fill({ options: ['Tea', 'Coffee', 'Milk'] })
    type(optionBoxes()[11], 'Water')
    fireEvent.click(screen.getAllByRole('button', { name: 'Remove' })[1])
    expect(optionBoxes()).toHaveLength(11)
    fireEvent.click(button())
    await screen.findByText(/created successfully/)
    expect(JSON.parse(global.fetch.mock.calls[0][1].body).options).toEqual(['Tea', 'Milk', 'Water'])
  })

  it.each([
    ['no title', { title: '  ' }, 'Poll title is required'],
    ['a title over 64 characters', { title: 'x'.repeat(65) }, 'Poll title must be 64 characters or less'],
    ['no question', { question: '  ' }, 'Poll question is required'],
    ['a question over 255 characters', { question: 'x'.repeat(256) }, 'Question must be 255 characters or less'],
    ['one option', { options: ['Tea', '  '] }, 'At least 2 answer options are required'],
    ['an option over 255 characters', { options: ['Tea', 'x'.repeat(256)] }, 'Each option must be 255 characters or less'],
  ])('sends nothing with %s', (_, input, text) => {
    render(<EverythingPollCreator data={data} />)
    fill(input)
    fireEvent.click(button())
    expect(screen.getByText(text)).toBeInTheDocument()
    expect(global.fetch).not.toHaveBeenCalled()
  })

  it('locks the button while it works', async () => {
    let finish
    global.fetch.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    render(<EverythingPollCreator data={data} />)
    fill()
    fireEvent.click(button())
    expect(screen.getByRole('button', { name: 'Creating Poll...' })).toBeDisabled()
    finish(created)
    await waitFor(() => expect(button()).toBeEnabled())
  })

  it.each([
    [
      "the server's reason after a refusal",
      () => Promise.resolve(reply({ success: 0, error: "A poll with the title 'Best drink' already exists" })),
      "A poll with the title 'Best drink' already exists",
    ],
    ['a message after a network failure', () => Promise.reject(new Error('offline')), 'Network error: offline'],
  ])('shows %s, keeps the poll, and can be tried again', async (_, outcome, text) => {
    global.fetch.mockImplementationOnce(outcome).mockResolvedValueOnce(created)
    render(<EverythingPollCreator data={data} />)
    fill()
    fireEvent.click(button())
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(titleBox()).toHaveValue('Best drink')
    expect(optionBoxes().map((b) => b.value)).toEqual(['Tea', 'Coffee', '', ''])

    await waitFor(() => expect(button()).toBeEnabled())
    fireEvent.click(button())
    expect(await screen.findByText(/created successfully/)).toBeInTheDocument()
    expect(screen.queryByText(text)).toBeNull()
  })

  it('names the poll god in the instructions', () => {
    const { container } = render(<EverythingPollCreator data={data} />)
    const text = container.textContent.replace(/\s+/g, ' ')
    expect(text).toContain('until the current poll god, mauler, has made it the Current User Poll.')
    expect(text).toContain('/msg mauler, who will delete it.')
    expect(container.querySelectorAll('a[href="/user/mauler"]')).toHaveLength(2)
  })
})
