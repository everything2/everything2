import React from 'react'
import { screen, fireEvent, waitFor, showPage } from '../../test-utils'
import SQLPrompt from './SQLPrompt'

const show = (post, answer = { success: 1, formatStyle: 0 }) => showPage(<SQLPrompt />, '/api/sqlprompt', answer, post)
const answering = (results) => jest.fn(async () => ({ ok: true, json: async () => ({ success: 1, results }) }))
const run = (query) => {
  fireEvent.change(screen.getByPlaceholderText('Enter SQL query...'), { target: { value: query } })
  fireEvent.click(screen.getByRole('button', { name: /execute/i }))
}
const sent = (post) => post.mock.calls.map(([url, { body }]) => [url, JSON.parse(body)])

afterEach(() => { delete global.fetch })

describe('SQLPrompt', () => {
  it('runs a query and shows the rows (#4442)', async () => {
    const post = answering({
      error: 0, columns: ['id', 'label'],
      rows: [{ id: { value: '42', is_node_id: 1 }, label: { value: 'hello', is_node_id: 0 } }],
      row_count: 1, rows_fetched: 1, elapsed_time: '0.0010', affected_rows: 0,
    })
    await show(post)
    run('SELECT * FROM node')
    expect(await screen.findByText('hello')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: '42' })).toHaveAttribute('href', '/?node_id=42')
    expect(sent(post)).toEqual([['/api/sqlprompt/query', { query: 'SELECT * FROM node', hide_results: 0 }]])
  })

  it('shows what was wrong with a bad one', async () => {
    await show(answering({ error: 1, error_type: 'prepare', message: 'Bad SQL: nope', elapsed_time: '0.0001' }))
    run('garbage')
    expect(await screen.findByText(/Bad SQL: nope/)).toBeInTheDocument()
  })

  it('opens with the format they chose, and remembers a new one', async () => {
    const post = answering({})
    await show(post, { success: 1, formatStyle: 1 })
    expect(screen.getByRole('combobox')).toHaveValue('1')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '2' } })
    await waitFor(() => expect(sent(post)).toEqual([['/api/preferences/set', { sqlprompt_wrap: '2' }]]))
  })

  it.each([
    ['anyone else away', 'unauthorized', "Access DeniedYou really really shouldn't be playing with this."],
    ['a failure into words', 'Try later', 'Try later'],
  ])('turns %s', async (_, error, text) => {
    const { container } = await show(undefined, { success: 0, error })
    expect(container.textContent).toBe(text)
  })
})
