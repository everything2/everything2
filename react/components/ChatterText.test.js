import React from 'react'
import { render, screen } from '@testing-library/react'
import '@testing-library/jest-dom'
import parseMessageText from './ChatterText'

jest.mock('./ChatAuthor', () => ({ author }) => <a href={`/user/${author.title}`}>{author.title}</a>)
jest.mock('./ParseLinks', () => ({ text }) => <span>{text.replace(/\[([^\]|]*)(\|[^\]]*)?\]/g, '$1')}</span>)

const author = { node_id: 7, title: 'alice' }
const say = (msgtext) => render(<div data-testid="line">{parseMessageText({ msgtext, author_user: author })}</div>)
const line = () => screen.getByTestId('line')

describe('ChatterText', () => {
  it('shows /sanctify as a benediction', () => {
    say('/sanctify bob')
    expect(line()).toHaveTextContent('alice raises the hand of benediction...')
    expect(line()).toHaveTextContent('bob has been SANCTIFIED!')
  })

  it.each([
    ['fireball', 'BURSTS INTO FLAMES!!!'],
    ['conflagrate', 'CONFLAGRATES!!!'],
    ['immolate', 'IMMOLATES!!!'],
    ['singe', 'is slightly singed. *cough*'],
    ['explode', 'EXPLODES INTO PYROTECHNICS!!!'],
    ['limn', 'IS LIMNED IN FLAMES!!!'],
  ])('shows /%s as fire', (verb, effect) => {
    say(`/${verb} bob`)
    expect(line()).toHaveTextContent('alice fireballs bob')
    expect(line()).toHaveTextContent(`bob ${effect}`)
  })

  it("shows a fizzled fireball as the member's action", () => {
    say("/me's fireball fizzles.")
    expect(line()).toHaveTextContent("alice's fireball fizzles.")
    expect(line().querySelector('em')).not.toBeNull()
  })

  it('shows /death in small caps', () => {
    say('/death YOU ARE NOT FORGOTTEN')
    expect(line().querySelector('.chatter-small-caps')).toHaveTextContent('YOU ARE NOT FORGOTTEN')
  })

  it('shows plain chatter with the author', () => {
    say('hello room')
    expect(line()).toHaveTextContent('<alice> hello room')
  })
})
