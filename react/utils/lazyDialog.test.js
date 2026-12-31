import React from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import { lazyDialog } from './lazyDialog'
import { reportClientError } from './reportClientError'

jest.mock('./reportClientError', () => ({ reportClientError: jest.fn() }))

const Dialog = ({ isOpen, onClose, name }) => (
  <div data-testid="dialog" hidden={!isOpen}>
    <input aria-label={name} />
    <button onClick={onClose}>close</button>
  </div>
)
const never = () => {}

describe('a dialog that is downloaded when it is opened', () => {
  beforeEach(() => reportClientError.mockClear())

  it('is asked for once, when it is first opened, and keeps what was typed', async () => {
    const load = jest.fn(() => Promise.resolve({ default: Dialog }))
    const Lazy = lazyDialog({ load, action: 'opening it' })
    const { rerender } = render(<Lazy isOpen={false} onClose={never} name="note" />)
    expect(load).not.toHaveBeenCalled()

    rerender(<Lazy isOpen onClose={never} name="note" />)
    fireEvent.change(await screen.findByLabelText('note'), { target: { value: 'half a tho' } })
    rerender(<Lazy isOpen={false} onClose={never} name="note" />)
    expect(screen.getByTestId('dialog')).not.toBeVisible()
    rerender(<Lazy isOpen onClose={never} name="note" />)
    expect(screen.getByLabelText('note')).toHaveValue('half a tho')

    // Another one on the page opens at once
    render(<Lazy isOpen onClose={never} name="second" />)
    expect(screen.getByLabelText('second')).toBeInTheDocument()
    expect(load).toHaveBeenCalledTimes(1)
  })

  it('says so when it cannot be downloaded, and can be tried again', async () => {
    const load = jest.fn()
      .mockReturnValueOnce(Promise.reject(new Error('Loading chunk 7 failed')))
      .mockReturnValue(Promise.resolve({ default: Dialog }))
    const Lazy = lazyDialog({ load, action: 'opening it' })
    render(<Lazy isOpen onClose={never} name="note" />)

    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }))
    expect(reportClientError).toHaveBeenCalledWith('network_error', 'Loading chunk 7 failed', { action: 'opening it' }, expect.anything())
    expect(await screen.findByLabelText('note')).toBeInTheDocument()
  })
})
