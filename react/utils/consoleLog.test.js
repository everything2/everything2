const fs = require('fs')
const path = require('path')

/**
 * Keeps console.log (and .debug / .info) out of the code we ship. An error belongs in
 * reportClientError, which reaches the server's log; anything else is leftover debugging.
 */
const REACT_DIR = path.join(__dirname, '..')

// Files allowed to log, relative to react/. Keep it empty if you can.
const ALLOWED = []

const shippedFiles = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
  const full = path.join(dir, entry.name)
  if (entry.isDirectory()) return entry.name.startsWith('__') ? [] : shippedFiles(full)
  return /\.jsx?$/.test(entry.name) && !/\.test\.jsx?$/.test(entry.name) ? [full] : []
})

describe('console.log', () => {
  it('is not used in shipped React code', () => {
    const files = shippedFiles(REACT_DIR)
    expect(files.length).toBeGreaterThan(100)

    const found = files
      .map((file) => [path.relative(REACT_DIR, file), fs.readFileSync(file, 'utf8')])
      .filter(([name]) => !ALLOWED.includes(name))
      .flatMap(([name, source]) => source.split('\n')
        .map((line, i) => (/\bconsole\.(log|debug|info)\s*\(/.test(line) ? `${name}:${i + 1}` : null))
        .filter(Boolean))

    expect(found).toEqual([])
  })
})
