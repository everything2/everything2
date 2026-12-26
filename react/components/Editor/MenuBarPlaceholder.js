import React from 'react'
import { FaAlignLeft, FaAlignCenter, FaAlignRight } from 'react-icons/fa'

/**
 * MenuBarPlaceholder - looks like MenuBar and does nothing, for while the editor is being
 * downloaded. The same buttons in the same groups wrap the same way, so the text below doesn't
 * move when the real toolbar replaces it. MenuBar needs TipTap; this file must not import it.
 *
 * A button added to MenuBar goes here too (tests/e2e/lazy-editor.spec.js compares the heights).
 */
const icon = (Icon) => <Icon className="editor-menubar__icon" />

const GROUPS = [
  [<strong>B</strong>, <em>I</em>, <u>U</u>, <s>S</s>, <>X<sub>2</sub></>, <>X<sup>2</sup></>],
  'paragraph',
  ['•', '1.'],
  ['"', '</>', '{ }', '─'],
  [icon(FaAlignLeft), icon(FaAlignCenter), icon(FaAlignRight)],
  ['[link]'],
  ['[<…>]'],
  ['⊞'],
  ['↩', '↪']
]

const MenuBarPlaceholder = () => (
  <div className="editor-menubar">
    {GROUPS.map((group, i) => (
      <div key={i} className={`editor-menubar__group${i === GROUPS.length - 1 ? ' editor-menubar__group--no-border' : ''}`}>
        {group === 'paragraph' ? (
          <select className="editor-menubar__select" disabled>
            <option>Paragraph</option>
          </select>
        ) : group.map((label, j) => (
          <button key={j} type="button" className="editor-menubar__btn editor-menubar__btn--disabled" disabled>
            {label}
          </button>
        ))}
      </div>
    ))}
  </div>
)

export default MenuBarPlaceholder
