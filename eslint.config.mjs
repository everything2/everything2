// Lint for bugs, not style (#4611). Run it with `npm run lint`; devbuild's test phase runs it too.
// Every rule is an error, and errors fail the build. An effect that leaves out a dependency on
// purpose says why: // eslint-disable-next-line react-hooks/exhaustive-deps -- <reason>
import babelParser from '@babel/eslint-parser'
import react from 'eslint-plugin-react'
import reactHooks from 'eslint-plugin-react-hooks'
import globals from 'globals'

const rules = {
  'no-undef': 'error',
  'no-dupe-keys': 'error',
  'no-unreachable': 'error',
  'no-unused-vars': ['error', { argsIgnorePattern: '^_', caughtErrors: 'none', ignoreRestSiblings: true }],
}

// An overlay or dialog role on a plain element
const plainElement = 'JSXOpeningElement[name.name=/^[a-z]/] > JSXAttribute'
const handMadeDialogs = [
  `${plainElement}[name.name="className"] Literal[value=/overlay|backdrop/]`,
  `${plainElement}[name.name="className"] TemplateElement[value.raw=/overlay|backdrop/]`,
  `${plainElement}[name.name="role"] Literal[value="dialog"]`,
]

export default [
  { linterOptions: { reportUnusedDisableDirectives: 'error' } },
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
      // Ask with ConfirmActionModal and report beside the control: browsers' own dialogs
      // block the page and can't be styled (#4585)
      'no-alert': 'error',
      // Dialogs go through components/Modal.js, which handles focus, Escape and screen readers (#4584)
      'no-restricted-syntax': ['error', ...handMadeDialogs.map((selector) => ({
        selector,
        message: 'Use components/Modal.js for dialogs instead of an overlay of your own.',
      }))],
      // Only the two classic hooks rules: the plugin's newer ones are for the React compiler,
      // which the site doesn't use
      'react-hooks/rules-of-hooks': 'error',
      'react-hooks/exhaustive-deps': 'error',
      'react/jsx-key': 'error',
      // The site's build needs React in scope for JSX; Jest's doesn't, so its tests can't tell
      'react/react-in-jsx-scope': 'error',
      // These two report nothing: they tell no-unused-vars that JSX uses a name
      'react/jsx-uses-vars': 'error',
      'react/jsx-uses-react': 'error',
    },
  },
  {
    // Page components get the page data as props: e2 for the page, user for the viewer (#5218)
    files: ['react/components/Documents/**/*.js'],
    ignores: ['**/*.test.js'],
    rules: {
      'no-restricted-properties': ['error', {
        object: 'window',
        property: 'e2',
        message: 'Use the e2 or user prop.',
      }],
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
