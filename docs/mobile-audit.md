# Mobile Optimization Audit Report

**Generated:** 2026-12-19 (regenerated; the 2026-11-16 run reported 43 real components with issues, 33 of them duplicate H1s)
**Last verified:** 2026-12-19
**Tool:** `node tools/mobile-audit.js` (static scan of `react/components/Documents/*.js`; no browser)

> **Count caveat:** the tool's glob also matches co-located `*.test.js` files (246 of the 481 counted), which inflates "Total" and the pass rate. Against the 235 real Document components, 16 have issues (~93% pass). The issue lists below contain only real components.

## Summary

| Metric | Count |
|--------|-------|
| Total document components | 481 |
| Components with issues | 16 |
| Components passing | 465 |
| Pass rate | 97% |

## Issues by Type

| Issue Type | Count | Severity | Description |
|------------|-------|----------|-------------|
| DUPLICATE_H1 | 0 | Warning | Component renders its own H1 when PageHeader already provides one |
| MISSING_USE_IS_MOBILE | 16 | Info | No responsive hook for mobile-specific styling |
| HARDCODED_PADDING | 4 | Info | Fixed padding that doesn't adapt to mobile |
| HARDCODED_MAX_WIDTH | 3 | Info | Fixed maxWidth that doesn't adapt to mobile |

---

## Priority 1: Duplicate H1 Tags (0 files)

These components render their own `<h1>` tag, creating duplicate headings since PageHeader already renders the page title. This is a **user-visible issue** that affects both UX and accessibility.

**Fix pattern:**
1. Remove the `<h1>` element from the component
2. Keep any intro/description text as a `<p>` element
3. Remove unused `headerStyle` and `titleStyle` constants

**Example (from CoolArchive.js):**
```jsx
// BEFORE - duplicate H1
<div style={headerStyle}>
  <h1 style={titleStyle}>Cool Archive</h1>
  <p style={introStyle}>Description text...</p>
</div>

// AFTER - no duplicate H1
<p style={introStyle}>Description text...</p>
```

### Files to fix:

None. The 33 duplicate headings listed in the 2026-11-16 run were removed in #4903.

---

## Priority 2: Hardcoded Dimensions (7 files)

These components have hardcoded padding or maxWidth that doesn't adapt to mobile viewports.

**Fix pattern:**
```jsx
// Add import
import { useIsMobile } from '../../hooks/useMediaQuery'

// Add hook
const isMobile = useIsMobile()

// Update styles
const containerStyle = {
  padding: isMobile ? '0' : '20px',
  maxWidth: isMobile ? '100%' : '1200px',
  margin: '0 auto'
}
```

### Files with hardcoded padding:

- [ ] DoIHaveSwineFlu.js
- [ ] EverythingUserPoll.js
- [ ] TeddismsGenerator.js
- [ ] UserRelations.js

### Files with hardcoded maxWidth:

- [ ] DoIHaveSwineFlu.js
- [ ] EverythingUserPoll.js
- [ ] UserRelations.js

---

## Priority 3: Missing useIsMobile Hook (16 files)

These components have inline styles but don't use the `useIsMobile` hook for responsive behavior. Lower priority since CSS media queries may handle basic cases.

<details>
<summary>Click to expand full list (16 files)</summary>

- CategoryEdit.js
- DoIHaveSwineFlu.js
- E2ColorToy.js
- EditorBeta.js
- EverythingPollCreator.js
- EverythingUserPoll.js
- IronNoderProgress.js
- Nodegroup.js
- NodingSpeedometer.js
- QuickRename.js
- ReputationGraph.js
- Settings.js
- SiteTrajectory.js
- TeddismsGenerator.js
- UserEdit.js
- UserRelations.js

</details>

---

## How to Use This Report

1. **Start with Priority 1** (Duplicate H1s) - these are user-visible issues (currently none)
2. **Verify programmatically** with `node tools/mobile-layout-checker.js [url]` (dev only; checks overflow, touch targets, text size via computed styles) — fall back to `node tools/browser-debug.js screenshot-mobile [url]` only for spot checks
3. **Mark items complete** by ticking the checkbox in this document
4. **Re-run audit** periodically: `node tools/mobile-audit.js --markdown > docs/mobile-audit.md`

## Related Tools

- `node tools/mobile-audit.js` - Run full audit (exits 1 when any file has issues)
- `node tools/mobile-audit.js --h1-only` - List only duplicate H1 files
- `node tools/mobile-audit.js --json` - JSON output for scripting
- `node tools/mobile-layout-checker.js [url] | --sweep [--quick|--all-themes] [--user U] [--json]` - Computed-style mobile layout checks
- `node tools/browser-debug.js screenshot-mobile [url]` - Take mobile screenshot
- `node tools/browser-debug.js screenshot-as-mobile [user] [url]` - Mobile screenshot as user

