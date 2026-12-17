/**
 * Username rules for signing up (#4693).
 *
 * The server checks the same rules in the same order (Everything::Application::username_problem)
 * and reports the same codes from GET /api/user/available and POST /api/signup, so the forms can
 * say which rule a name breaks instead of always "invalid characters".
 */
export const MAX_USERNAME_LENGTH = 20

export const USERNAME_PROBLEM_MESSAGES = {
  empty: 'Username is required',
  too_long: `Usernames can be at most ${MAX_USERNAME_LENGTH} characters`,
  bad_characters: "Usernames can't contain [ ] < > & { } | / or \\",
  no_letters: 'Usernames need at least one letter or number',
  edge_space: "Usernames can't start or end with a space",
  double_space: "Usernames can't have two spaces in a row",
  mixed_separators: "Usernames can't mix spaces and underscores",
}

// Which rule a username breaks, as a code, or null if it's fine
export const usernameProblem = (name) => {
  const username = name || ''
  if (username === '') return 'empty'
  if ([...username].length > MAX_USERNAME_LENGTH) return 'too_long'
  if (/[[\]<>&{}|/\\]/.test(username)) return 'bad_characters'
  if (/^[^\p{L}\p{N}_]+$/u.test(username)) return 'no_letters' // Perl's \W, Unicode-aware
  if (/^\s|\s$/.test(username)) return 'edge_space'
  if (/\s\s/.test(username)) return 'double_space'
  if (/ .*_|_.* /.test(username)) return 'mixed_separators'
  return null
}

// What to tell someone about a problem code; the server's own message for a code we don't know
export const usernameProblemMessage = (problem, serverMessage) =>
  USERNAME_PROBLEM_MESSAGES[problem] || serverMessage || "That username isn't allowed"
