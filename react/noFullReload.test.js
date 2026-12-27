import fs from 'fs'
import path from 'path'

// A change shows by updating what is on the page, not by loading the page again (#4586).
// These are the exceptions: they change who you are, or the style of the whole page, or are a
// "try again" for the page itself. AdminModal and E2NodeDisplay (publishing) are still to do.
const MAY_RELOAD = [
  'components/AdminModal.js',
  'components/Documents/BlindVotingBooth.js',
  'components/Documents/NatesSecretUnborgDoc.js',
  'components/Documents/TheCatwalk.js',
  'components/Documents/ThemeNirvana.js',
  'components/E2NodeDisplay.js',
  'components/LoginForm.js',
  'router/navigator.js',
]

const sources = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
  const file = path.join(dir, entry.name)
  if (entry.isDirectory()) return sources(file)
  return entry.name.endsWith('.js') && !entry.name.endsWith('.test.js') ? [file] : []
})

it('only these files load the whole page again', () => {
  const found = sources(__dirname)
    .filter((file) => /location\.reload\(/.test(fs.readFileSync(file, 'utf8')))
    .map((file) => path.relative(__dirname, file))
  expect(found.sort()).toEqual(MAY_RELOAD)
})
