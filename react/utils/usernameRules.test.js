import { usernameProblem, usernameProblemMessage, USERNAME_PROBLEM_MESSAGES } from './usernameRules'

// The same table as t/063_signup_api.t, which checks the server's username_problem (#4693)
const CASES = [
  ['', 'empty'],
  ['  ', 'no_letters'],
  [' testuser', 'edge_space'],
  ['testuser ', 'edge_space'],
  ['test  user', 'double_space'],
  [' test_', 'edge_space'],
  ['_ test', 'mixed_separators'],
  ['test[user]', 'bad_characters'],
  ['test<user>', 'bad_characters'],
  ['test&user', 'bad_characters'],
  ['test{user}', 'bad_characters'],
  ['test|user', 'bad_characters'],
  ['test/user', 'bad_characters'],
  ['!!!', 'no_letters'],
  ['a'.repeat(21), 'too_long'],
]

describe('usernameProblem', () => {
  it.each(CASES)('%j breaks %s', (name, problem) => {
    expect(usernameProblem(name)).toBe(problem)
  })

  it.each([['Ordinary Name'], ['under_score'], ['a'.repeat(20)], ['Zoë'], ['日本語'], ['x1']])(
    '%j is fine', (name) => {
      expect(usernameProblem(name)).toBeNull()
    }
  )

  it('counts characters, not UTF-16 units', () => {
    expect(usernameProblem('😀'.repeat(20))).toBe('no_letters') // 20 characters: not too long
    expect(usernameProblem('a'.repeat(19) + '😀😀')).toBe('too_long')
  })
})

describe('usernameProblemMessage', () => {
  it('says the length limit for a name that is too long', () => {
    expect(usernameProblemMessage('too_long')).toBe('Usernames can be at most 20 characters')
  })
  it('lists the characters that are not allowed', () => {
    expect(usernameProblemMessage('bad_characters')).toBe("Usernames can't contain [ ] < > & { } | / or \\")
  })
  it('has a message for every code', () => {
    for (const [, problem] of CASES) expect(USERNAME_PROBLEM_MESSAGES[problem]).toBeTruthy()
  })
  it("falls back to the server's message for a code it doesn't know", () => {
    expect(usernameProblemMessage('new_rule', 'Something new')).toBe('Something new')
    expect(usernameProblemMessage(undefined)).toBe("That username isn't allowed")
  })
})
