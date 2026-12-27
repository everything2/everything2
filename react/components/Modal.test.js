import React, { useState } from 'react'
import { render, screen, fireEvent } from '@testing-library/react'
import Modal from './Modal'

const escape = () => fireEvent.keyDown(document.activeElement, { key: 'Escape', code: 'Escape' })
const clickBackdrop = () => fireEvent.click(document.querySelector('.modal-overlay'))

const Page = (props) => {
  const [open, setOpen] = useState(false)
  return (
    <>
      <button onClick={() => setOpen(true)}>Open</button>
      <Modal isOpen={open} onClose={() => setOpen(false)} label="Soup" className="soup" {...props}>
        <button>Stir</button>
        <button>Taste</button>
      </Modal>
    </>
  )
}

const openPage = (props) => {
  render(<Page {...props} />)
  const opener = screen.getByText('Open')
  opener.focus()
  fireEvent.click(opener)
  return opener
}

const dialog = () => screen.queryByRole('dialog', { name: 'Soup' })

describe('Modal', () => {
  it('leaves nothing in the page while closed', () => {
    render(<Page />)
    expect(document.querySelector('.modal-overlay')).toBeNull()
    expect(document.querySelector('.ReactModalPortal')).toBeNull()
  })

  it('is a named, modal dialog that takes the focus and gives it back', () => {
    const opener = openPage()
    expect(dialog()).toHaveAttribute('aria-modal', 'true')
    expect(dialog()).toHaveClass('soup')
    expect(dialog()).toHaveFocus()
    escape()
    expect(dialog()).toBeNull()
    expect(opener).toHaveFocus()
  })

  it('leaves the focus on a field that asks for it', () => {
    render(<Modal label="Soup" onClose={() => {}}><input aria-label="Name" autoFocus /></Modal>)
    expect(screen.getByLabelText('Name')).toHaveFocus()
  })

  it('keeps Tab inside, both ways', () => {
    openPage()
    const [stir, taste] = [screen.getByText('Stir'), screen.getByText('Taste')]
    // jsdom has no layout, and react-modal skips what has no size
    const width = jest.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockReturnValue(50)
    taste.focus()
    fireEvent.keyDown(taste, { key: 'Tab', code: 'Tab' })
    expect(stir).toHaveFocus()
    fireEvent.keyDown(stir, { key: 'Tab', code: 'Tab', shiftKey: true })
    expect(taste).toHaveFocus()
    width.mockRestore()
  })

  it('closes on the backdrop, not on a click inside', () => {
    openPage()
    fireEvent.click(dialog())
    expect(dialog()).toBeInTheDocument()
    clickBackdrop()
    expect(dialog()).toBeNull()
  })

  it.each([
    ['closeOnBackdrop={false}', { closeOnBackdrop: false }, { backdrop: false, esc: true }],
    ['closeOnEscape={false}', { closeOnEscape: false }, { backdrop: true, esc: false }],
    ['busy', { busy: true }, { backdrop: false, esc: false }],
  ])('%s', (_, props, closes) => {
    const onClose = jest.fn()
    render(<Modal label="Soup" onClose={onClose} {...props}>Hot</Modal>)
    clickBackdrop()
    expect(onClose).toHaveBeenCalledTimes(closes.backdrop ? 1 : 0)
    onClose.mockClear()
    escape()
    expect(onClose).toHaveBeenCalledTimes(closes.esc ? 1 : 0)
  })

  it('keeps the focus when the button that has it is disabled or goes away', () => {
    const Sender = ({ step }) => (
      <Modal label="Soup" onClose={() => {}}>
        {step < 2 && <button disabled={step === 1}>Send</button>}
        <button>Other</button>
      </Modal>
    )
    const { rerender } = render(<Sender step={0} />)
    screen.getByText('Send').focus()
    rerender(<Sender step={1} />)
    expect(dialog()).toHaveFocus()

    rerender(<Sender step={0} />)
    screen.getByText('Send').focus()
    rerender(<Sender step={2} />)
    expect(dialog()).toHaveFocus()

    screen.getByText('Other').focus()
    rerender(<Sender step={2} />)
    expect(screen.getByText('Other')).toHaveFocus()
  })

  it('Escape closes only the dialog on top', () => {
    const onCloseOuter = jest.fn()
    const onCloseInner = jest.fn()
    const Pair = ({ inner }) => (
      <>
        <Modal label="Inner" isOpen={inner} onClose={onCloseInner}>In</Modal>
        <Modal label="Outer" onClose={onCloseOuter}>Out</Modal>
      </>
    )
    const { rerender } = render(<Pair inner={false} />)
    rerender(<Pair inner />)
    // Opened last, so it comes last in the page and covers the other
    expect([...document.querySelectorAll('[role="dialog"]')].pop()).toHaveTextContent('In')
    escape()
    expect(onCloseInner).toHaveBeenCalledTimes(1)
    expect(onCloseOuter).not.toHaveBeenCalled()
  })
})
