// Lint for bugs, not style (#4611). Run it with `npm run lint`; devbuild's test phase runs it too.
// Errors fail the build. Warnings are a to-do list: fix one when you're in the file anyway.
import babelParser from '@babel/eslint-parser'
import react from 'eslint-plugin-react'
import reactHooks from 'eslint-plugin-react-hooks'
import globals from 'globals'

const rules = {
  'no-undef': 'error',
  'no-dupe-keys': 'error',
  'no-unreachable': 'error',
  'no-unused-vars': ['warn', { argsIgnorePattern: '^_', caughtErrors: 'none', ignoreRestSiblings: true }],
}

export default [
  {
    files: ['react/**/*.js'],
    languageOptions: {
      parser: babelParser, // reads babel.config.js, so it accepts what the build accepts
      globals: {
        ...globals.browser,
        e2: 'writable', // the page data the server writes into every page
        process: 'readonly', // webpack fills in process.env.NODE_ENV
      },
    },
    settings: { react: { version: 'detect' } },
    plugins: { react, 'react-hooks': reactHooks },
    rules: {
      ...rules,
      // Only the two classic hooks rules: the plugin's newer ones are for the React compiler,
      // which the site doesn't use
      'react-hooks/rules-of-hooks': 'error',
      'react-hooks/exhaustive-deps': 'warn',
      'react/jsx-key': 'error',
      // The site's build needs React in scope for JSX; Jest's doesn't, so its tests can't tell
      'react/react-in-jsx-scope': 'error',
      // These two report nothing: they tell no-unused-vars that JSX uses a name
      'react/jsx-uses-vars': 'error',
      'react/jsx-uses-react': 'error',
    },
  },
  {
    files: ['react/**/*.test.js', 'react/test-*.js', 'react/**/__mocks__/**/*.js'],
    languageOptions: { globals: { ...globals.jest, ...globals.node } },
  },
  {
    files: ['tools/**/*.js', 'etc/**/*.js', '*.config.js'],
    languageOptions: { sourceType: 'commonjs' },
  },
  {
    // Run by Node, but Playwright and Puppeteer callbacks run in the page
    files: ['tests/**/*.js', 'tools/**/*.{js,mjs}', 'etc/**/*.js', '*.config.{js,mjs}'],
    languageOptions: { globals: { ...globals.node, ...globals.browser, e2: 'readonly' } },
    rules,
  },
]
