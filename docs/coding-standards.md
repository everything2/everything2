# Everything2 Coding Standards

**Date:** 2025-11-08
**Status:** Active Guidelines
**Last verified:** 2026-12-19

E2-specific code gotchas (HTTP 200 API errors, blessed vs hashref nodes, JSON UTF-8, no Delegation calls from controllers, `dateFormat.js`, LinkNode encoding) live in the repo-root `CLAUDE.md`; this file covers general style.

## Purpose

This document defines coding standards for E2 modernization work. These standards ensure consistency, maintainability, and compliance with Perl Best Practices and perlcritic.

## Perl Coding Standards

### Hash Dereferencing

**Preferred:** Use arrow operator `->{}` for hash dereferencing

```perl
# ✅ GOOD - Arrow operator (Perl Best Practices)
my $value = $ref->{key};
my $nested = $object->{user}->{name};
my $node_id = $NODE->{node_id};
my $user_id = $USER->{user_id};
```

**Avoid:** Double-sigil dereferencing

```perl
# ❌ AVOID - Double-sigil (legacy style)
my $value = $$ref{key};
my $nested = $$object{user}{name};
my $node_id = $$NODE{node_id};
my $user_id = $$USER{user_id};
```

**Rationale:**
- Perl Best Practices recommendation (Damian Conway)
- Required by perlcritic
- More readable and consistent
- Clearer precedence rules
- Easier to parse visually

**References:**
- Perl Best Practices, Chapter 6: References
- perlcritic policy: `ProhibitDoubleDesigilation`

### SQL Security

**Required:** Use prepared statements with placeholders for all SQL queries

```perl
# ✅ GOOD - Prepared statement with placeholders
my $sth = $dbh->prepare('SELECT * FROM user WHERE user_id=?');
$sth->execute($user_id);

# ✅ GOOD - Using quote() for values
my $result = $DB->sqlSelect('*', 'user',
    'user_id=' . $DB->quote($user_id));

# ❌ BAD - Direct interpolation
my $sth = $dbh->do("SELECT * FROM user WHERE user_id=$user_id");
```

**Integer Validation:**

```perl
# ✅ GOOD - Validate integers before use
foreach my $id (@node_ids) {
    die "Invalid node ID: $id" unless $id =~ /^\d+$/;
}

# ✅ GOOD - Use int() for user input (in an API controller)
my $id = int($REQUEST->param('node_id') // 0);
```

New Page/controller code should not read request params at all — URL params are a React concern resolved through `/api/*` endpoints; the API is the validation boundary.

### Nodes by name: the exact title

`$DB->getNode('Content Editors', 'usergroup')`, not `'content editors'`. MySQL ignores case, so the other
spelling finds the node, but the node cache doesn't, so it goes to the database every time (the editor check did,
some 60 queries a page). `t/492` checks the names written in the code.

### Classes: Object::Pad

Every class in `ecore/` that isn't plain Perl is an Object::Pad class (2026-12-27). Moose isn't installed: `t/489`
fails if something uses it. A test that needs a stand-in class has `t/lib/MockClass.pm`. `Everything::NodeBase`, `Everything::Application` and `Everything::Configuration` are plain classes
holding a hash.

```perl
# ✅ GOOD - an API: Object::Pad
use Object::Pad;

class Everything::API::gifts :isa(Everything::API) :does(Everything::Roles::Bestow);

use namespace::autoclean;
use Everything::Guard;

field $wrapped = 0;                      # private to the class; nobody outside can poke at it

sub routes { return { 'POST /' => 'give' } }

method give ($REQUEST) { ... }           # $self is there already; a `sub` that takes $self works too,
                                         # but can't see fields
guard NoGuest => qw(give);
1;
```

- An API, page or controller object lasts as long as its worker process. Never keep anything about a request or a member in a `field`.
- A constant is a `sub` that returns it, which a subclass can override.
- A role's methods must be `method`s (its `sub`s don't reach the class), and `$obj->{field}` doesn't work.

- An attribute that's worked out when first asked for: `field $x;` and `method x { return $x //= $self->_build_x }`.
- `new` refuses a name that isn't a `:param` field.

**Avoid:** Old-style blessed references for new code

```perl
# ❌ AVOID for new code - Old-style OOP
package Everything::MyModule;

sub new {
    my ($class, %args) = @_;
    return bless \%args, $class;
}
```

### Modern Perl Features

**Preferred:** Use modern Perl features

```perl
# ✅ GOOD - use strict and warnings
use strict;
use warnings;

# ✅ GOOD - Lexical variables (my)
my $variable = 'value';
my @array = (1, 2, 3);
my %hash = (key => 'value');

# ✅ GOOD - Three-argument open
open my $fh, '<', $filename or die "Cannot open $filename: $!";

# ❌ AVOID - Two-argument open
open FH, $filename or die;
```

### String Quoting

**Preferred:** Use single quotes for strings, double quotes when interpolation needed

```perl
# ✅ GOOD - Single quotes for literals
my $string = 'Hello World';
my $sql = 'SELECT * FROM user WHERE user_id=?';

# ✅ GOOD - Double quotes for interpolation
my $message = "User: $username";
my $query = "SELECT * FROM $table WHERE id=$id";

# ✅ GOOD - qq{} for SQL with quotes
my $sql = qq{INSERT INTO user (name, email) VALUES ('$name', '$email')};
```

### Error Handling

**Required:** Always check return values

```perl
# ✅ GOOD - Check database operations
my $sth = $dbh->prepare($sql) or die "Prepare failed: " . $dbh->errstr;
$sth->execute(@params) or die "Execute failed: " . $sth->errstr;

# ✅ GOOD - eval for exception handling
eval {
    $self->risky_operation();
};
if ($@) {
    warn "Operation failed: $@";
    return;
}

# ❌ AVOID - Ignoring return values
$dbh->prepare($sql);
$sth->execute(@params);
```

### Comments

**Required:** Document non-obvious code

```perl
# ✅ GOOD - Clear comments explaining why
# Fixed SQL injection: validate node IDs as integers before query
foreach my $id (@node_ids) {
    die "Invalid node ID: $id" unless $id =~ /^\d+$/;
}

# ✅ GOOD - Comment the invariant, not the exploit
# Placeholders only: values here can be user-supplied
my $sth = $dbh->prepare('UPDATE table SET col=? WHERE id=?');

# ❌ AVOID - Obvious comments
my $count = 0;  # Initialize count to zero
```

## JavaScript Coding Standards

**Linting:** `npm run lint` runs ESLint over `react/`, `tests/`, `tools/` and the config files (`eslint.config.mjs`, #4611). It looks for bugs, not style:

- Every rule is an error and fails devbuild's test phase: a hook called after an early `return`, a list without keys, an undefined or unused name, a duplicate object key, unreachable code, an effect that leaves out something it uses.
- Read an `exhaustive-deps` error before adding what it asks for: an effect that fetches will then fetch again whenever that value changes. Move constants out of the component, and wrap a function the effect calls in `useCallback`. When an effect is meant to run at one moment only, say why: `// eslint-disable-next-line react-hooks/exhaustive-deps -- once; usePolling does the rest`. A disable that's no longer needed is an error too.
- Start a parameter's name with `_` when it has to be there but isn't used.

When a component needs its data before it can call its hooks, don't return early above them. Split it, so the outer component decides and the inner one has the hooks (`Usergroup.js`, `WriteupDisplay.js`).

### Modern JavaScript

**Required:** Use ES6+ features for all new JavaScript

```javascript
// ✅ GOOD - const/let instead of var
const element = document.querySelector('#id');
let counter = 0;

// ✅ GOOD - Arrow functions
const handleClick = (event) => {
    console.log('Clicked:', event.target);
};

// ✅ GOOD - Template literals
const message = `User ${username} logged in at ${timestamp}`;

// ✅ GOOD - Destructuring
const { name, email } = user;
const [first, second] = array;

// ❌ AVOID - var (function scoped)
var element = document.getElementById('id');
```

### DOM Manipulation

**Required:** Use vanilla JS / React. jQuery is no longer loaded by the site (retired in #3995, January 2026), so the legacy example below is for reading old code only

```javascript
// ✅ GOOD - Vanilla JS (modern browsers)
const element = document.querySelector('#id');
element.addEventListener('click', handleClick);
element.classList.add('active');

// ⚠️ LEGACY - jQuery (only for existing code)
const element = $('#id');
element.on('click', handleClick);
element.addClass('active');
```

### React Components

**Required:** Use functional components with hooks

```javascript
// ✅ GOOD - Functional component with hooks
import { useState, useEffect } from 'react';

const MyComponent = ({ prop1, prop2 }) => {
    const [state, setState] = useState(initialValue);

    useEffect(() => {
        // Effect logic
    }, [dependencies]);

    return <div>{state}</div>;
};

// ❌ AVOID for new code - Class components
class MyComponent extends React.Component {
    constructor(props) {
        super(props);
        this.state = { value: 0 };
    }
    render() {
        return <div>{this.state.value}</div>;
    }
}
```

### Calling the API

Always through `react/utils/api.js`, never `fetch` (`react/apiCalls.test.js` fails otherwise):

```javascript
import api from '../utils/api'

const data = await api.post(`/api/drafts/${id}`, { title })
if (data.success) setSaved(true)
else setError(data.error || 'The draft could not be saved')
```

- The answer is the parsed body. A refusal is an answer: its `success` is 0 whatever HTTP status it came with
  (then `status` is there too).
- It throws only when there is no answer: the network or the server failed. Catch it where the member is waiting.
- What's worth looking into is reported to `/api/client_errors` already.
- `api.get(path, params)` leaves out empty parameters. `api.poll(path)` is for what the page asks by itself on a
  timer: it doesn't count as the member being active, and skips the browser's cache.
- A page whose data comes from one address can use `usePageData`, which keeps loading, error and reload.
- Until the answer comes, show `<Loading />` or `<Loading what="polls" />` (`react/components/Loading.js`).

### Dates

Format timestamps with `react/utils/dateFormat.js` (`formatDate`, `formatShortDate`, `formatDateTime`, `formatTime`), never `toLocaleDateString` directly — server timestamps are UTC (see #4056).

### Asset Pipeline

**Required:** All JavaScript must go through asset pipeline

```perl
# ✅ GOOD - Use asset pipeline
my $js = '<script src="' . Everything::Assets->url('my-script.js') . '"></script>';

# ❌ AVOID - Inline JavaScript
my $js = '<script>function foo() { ... }</script>';
```

## Testing Standards

### Test Structure

**Required:** All tests must use Test::More

```perl
#!/usr/bin/perl -w

use strict;
use warnings;
use Test::More;

# Test code here

done_testing();
```

### Test Coverage

**Required:** New code must have tests

- **Critical code:** 80%+ coverage (aspirational — see `docs/code-coverage.md` for actual numbers)
- **New features:** 70%+ coverage (aspirational)
- **Bug fixes:** Test for regression
- **React:** co-located `Foo.test.js`; see `docs/react-testing.md`

### Test Naming

```perl
# ✅ GOOD - Descriptive test names
ok($result, "Function returns expected value");
is($count, 5, "Count is correct after operation");
like($error, qr/Invalid/, "Error message indicates invalid input");

# ❌ AVOID - Generic test names
ok($result, "test 1");
is($count, 5);
```

## Git Workflow Standards

### Branch Naming Convention

**Required format:** `issue/ISSUE_NUMBER/short-description`

All feature branches must follow this convention to maintain traceability between code changes and GitHub issues.

**Examples:**
```bash
git checkout -b issue/3597/broken-rdf-feed
git checkout -b issue/3594/auto-managed-googleads
git checkout -b issue/3591/redirect-to-dotcom
git checkout -b issue/3596/fix-sql-injection
```

**Components:**
- `issue/` - Fixed prefix indicating this is an issue-based branch
- `ISSUE_NUMBER` - GitHub issue number from https://github.com/everything2/everything2/issues
- `short-description` - Brief kebab-case description of the work

**Benefits:**
- Automatic issue/PR linking in GitHub
- Clear traceability in git history
- Easy identification of related work
- Consistent naming across team

**Invalid examples:**
```bash
# ❌ AVOID - No issue reference
git checkout -b fix-bug
git checkout -b new-feature

# ❌ AVOID - Wrong format
git checkout -b feature/add-login
git checkout -b bugfix/sql-error
```

### Commit Messages

**Format:**
```
Short summary (50 chars or less)

Longer description if needed, explaining:
- What changed
- Why it changed
- Any breaking changes or side effects

Fixes #issue-number
```

**Important:** Use `Fixes #issue-number` (not just `References`) to close an issue — but for umbrella issues that stay open across many PRs (e.g. #4259), use `Refs #N` instead. Use `Fixes` to:
- Automatically close the issue when PR is merged
- Create clickable links in GitHub
- Maintain traceability between commits and issues

**GitHub Keywords for Issue Linking:**
- `Fixes #123` - Closes the issue when merged
- `Closes #123` - Same as Fixes
- `Resolves #123` - Same as Fixes
- `Addresses #123` - Links but doesn't auto-close (for partial fixes)

**Examples:**

```
Security fix

Fixes #NNNN
```

**Security fixes (public repo):** the commit message, PR body, code comments and tests say only "security fix" — no endpoint names, exploit narrative or repro steps — and no detailed public issue is filed before the fix is live.

```
Add tests for SQL injection fixes

Created comprehensive test suite with 20 tests covering:
- IP blacklist validation
- Node ID validation
- SQL injection attempt rejection
- Edge cases and malicious input

Addresses #3596
```

```
Update documentation for code coverage

Added comprehensive guide for using Devel::Cover with
mod_perl limitations. Documented PSGI migration requirement.

Fixes #3598
```

### Commit Atomicity

**Preferred:** One logical change per commit

```
✅ GOOD:
- Commit 1: Fix SQL injection in links.pm
- Commit 2: Fix SQL injection in nodegroup.pm
- Commit 3: Add tests for SQL fixes

❌ AVOID:
- Commit 1: Fix all SQL injection and add tests and update docs
```

### Pull Request Creation

**Required:** All changes must go through pull requests

**Steps:**
1. Push your branch to your fork:
   ```bash
   git push origin issue/3596/fix-sql-injection
   ```

2. Create PR on GitHub at https://github.com/everything2/everything2/pulls

3. **PR Title:** Use clear, descriptive title
   - Example: "Fix SQL injection vulnerabilities in dataproviders"

4. **PR Description Template:**
   ```markdown
   ## Summary
   Brief description of what this PR does

   ## Changes
   - Bullet list of specific changes
   - File-by-file if extensive

   ## Testing
   - How you tested the changes
   - Test results
   - Manual testing steps if applicable

   ## Related Issues
   Fixes #3596

   ## Screenshots (if applicable)
   Before/after images for UI changes
   ```

5. **Link to Issue:** Use `Fixes #ISSUE_NUMBER` in PR description to:
   - Auto-link PR to issue
   - Auto-close issue when PR is merged
   - Maintain traceability

**PR Title Examples:**
```
✅ GOOD:
- "Fix SQL injection in links, nodegroup, and nodeparam dataproviders"
- "Add comprehensive test suite for SQL injection fixes"
- "Update documentation for code coverage infrastructure"

❌ AVOID:
- "fixes"
- "update"
- "WIP" (work in progress - use draft PRs instead)
```

**Draft PRs:**
- Use for work-in-progress
- Mark as "Ready for review" when complete
- Helps get early feedback without formal review

## Code Review Standards

### Before Submitting PR

**Checklist:**
- [ ] Branch follows naming convention: `issue/NUMBER/description`
- [ ] All commits have proper messages with `Fixes #NUMBER`
- [ ] Run perlcritic: `CRITIC_FULL=1 ./tools/critic.pl` (inside the container; see below)
- [ ] Run tests: `./docker/devbuild.sh` (full rebuild + `tools/parallel-test.sh`) or `./docker/run-tests.sh`
- [ ] Test locally: http://localhost:9080
- [ ] Check for security issues
- [ ] Add/update documentation
- [ ] PR description includes issue link

### Review Focus

**Reviewers should check:**
1. Security (SQL injection, XSS, etc.)
2. Performance (unnecessary queries, N+1 problems)
3. Style (follows standards)
4. Tests (adequate coverage)
5. Documentation (code comments, docs updated)

## Documentation Standards

### Code Comments

```perl
# ✅ GOOD - Explain why, not what
# Use prepared statement to prevent SQL injection
my $sth = $dbh->prepare('SELECT * FROM user WHERE id=?');

# Fixed: Previous code concatenated user input directly
# which allowed SQL injection attacks via malicious node IDs

# ❌ AVOID - Stating the obvious
# Prepare SQL statement
my $sth = $dbh->prepare('SELECT * FROM user WHERE id=?');
```

### POD Documentation

```perl
=head1 NAME

Everything::MyModule - Brief description

=head1 SYNOPSIS

    use Everything::MyModule;
    my $obj = Everything::MyModule->new();
    $obj->method();

=head1 DESCRIPTION

Longer description of what this module does.

=head1 METHODS

=head2 method_name

Description of what this method does.

=cut
```

## Security Standards

### Input Validation

**Required:** Validate all user input

```perl
# ✅ GOOD - Validate before use
die "Invalid node ID" unless $id =~ /^\d+$/;
die "Invalid email" unless $email =~ /^[\w\.-]+@[\w\.-]+\.\w+$/;

# ✅ GOOD - Whitelist, not blacklist
my %VALID_TYPES = map { $_ => 1 } qw(user writeup document);
die "Invalid type" unless $VALID_TYPES{$type};
```

### Secrets Management

**Required:** Never commit secrets

```perl
# ✅ GOOD - Use configuration
my $api_key = $CONFIG->{api_key};

# ✅ GOOD - Use environment variables
my $secret = $ENV{SECRET_KEY};

# ❌ NEVER - Hardcoded secrets
my $api_key = 'sk_live_abc123...';
```

## perlcritic Compliance

### Running perlcritic

```bash
# Default: "bugs" theme, severity 1, all of ecore/
./tools/critic.pl

# Full check ("core" theme, severity 1)
CRITIC_FULL=1 ./tools/critic.pl

# Check one file (takes a single file path, not a directory)
./tools/critic.pl ecore/Everything/MyModule.pm
```

`critic.pl` uses `/var/libraries/lib/perl5` and the repo's `.perlcriticrc`, so run it in the `e2devapp` container.

### Exceptions

When violations are necessary, use `## no critic`:

```perl
# Disable specific policy
## no critic (ProhibitStringyEval)
my $result = eval $code;
## use critic
```

**Document why:**
```perl
# String eval required for template engine
# TODO: Replace with safer alternative
## no critic (ProhibitStringyEval)
my $result = eval $code;
## use critic
```

## Migration from Legacy Code

### Gradual Improvement

When modifying legacy code:

1. **Fix what you touch** - Update to standards
2. **Don't break working code** - If it's not broken, be careful
3. **Add tests** - Cover the code you're changing
4. **Document changes** - Explain what and why

### Example Migration

```perl
# Legacy code (before):
my $id = $$NODE{node_id};
my $sth = $dbh->do("SELECT * FROM user WHERE id=$id");

# Modernized (after):
my $id = $NODE->{node_id};  # Fixed: Use arrow operator
# Fixed SQL injection: use prepared statement
my $sth = $dbh->prepare('SELECT * FROM user WHERE id=?');
$sth->execute($id);
```

## Questions?

For clarification on any standard, see:
- [Quick Reference](quick-reference.md) - Common patterns
- [Modernization Priorities](modernization-priorities.md) - Strategic direction
- Perl Best Practices (book) - Detailed Perl standards
- perlcritic documentation - Policy explanations

---

**Document Status:** Active
**Last Updated:** 2025-11-07 (facts re-verified 2026-12-19)
**Enforcement:** Required for all new code, encouraged for modified code
