# Nodelet Periodic Update System

**Purpose**: Keep nodelet data fresh via background polling with activity awareness
**Status**: Implemented
**Last verified**: 2026-12-26

---

## Overview

Everything that keeps itself fresh does it with one hook, `usePolling`. It pauses when nobody is looking, and catches up when they look again.

---

## Architecture

| Component | Location | Purpose |
|-----------|----------|---------|
| `useActivityDetection` | `react/hooks/useActivityDetection.js` | Shared sleep/wake + multi-tab detection |
| `usePolling` | `react/hooks/usePolling.js` | The timer, its pauses and the catching up. Every other poller calls it |
| `useChatterPolling` | `react/hooks/useChatterPolling.js` | Chatter-specific polling with incremental updates |
| `useOtherUsersPolling` | `react/hooks/useOtherUsersPolling.js` | Other Users polling |

Don't write a `setInterval` that fetches: `react/hooks/usePolling.test.js` lists the only files that may have one.

### Design Rationale

The system uses **individual polling per nodelet with shared activity detection** because:

1. **Different intervals**: Different nodelets have different freshness needs (chatter needs 45s, writeups need 5m)
2. **Hybrid-friendly**: Works during React migration with some legacy nodelets still active
3. **Simple**: Each component says what to fetch and how often; the hook decides when
4. **Testable**: Hooks can be tested independently

---

## Activity Detection

The `useActivityDetection` hook provides:

```javascript
const { isActive, isRecentlyActive, isTabVisible } = useActivityDetection(10)
```

| State | Meaning |
|-------|---------|
| `isActive` | User has interacted within last N minutes (default: 10) |
| `isRecentlyActive` | User has interacted within last 60 seconds |
| `isTabVisible` | This tab is currently the foreground tab in its window (`document.visibilityState`) |

### Events Monitored

- `mousedown`, `keydown`, `scroll`, `touchstart` — for `isActive` / `isRecentlyActive`
- `visibilitychange` — for `isTabVisible`; coming back to the tab also counts as activity

### Multi-Tab Behavior

Each tab polls independently while in the foreground, and stops polling when the tab is hidden. This replaced an earlier cookie-based "last active tab wins" heuristic that silently muted polling in all-but-one tabs when you had multiple E2 tabs open (#4061 — Chromium chatterbox not refreshing).

---

## Polling Intervals

| Nodelet | Interval | Hook | API Endpoint |
|---------|----------|------|--------------|
| **Chatterbox** | 45s recently-active / 2m otherwise | `useChatterPolling` | `/api/chatter/` |
| **Chatterbox mini-messages** | 2 minutes (when `showMessagesInChatterbox`) | `usePolling` | `/api/messages/` |
| **Other Users** | 2 minutes | `useOtherUsersPolling` | `/api/chatroom/` |
| **Messages** | 2 minutes | `usePolling` | `/api/messages/?limit=10` |
| **Notifications** | 2 minutes | `usePolling` | `/api/notifications/` |
| **New Writeups** | 5 minutes (logged-in only) | `usePolling` | `/api/newwriteups/` |
| **Mobile chat modal** | 30 seconds while open | `usePolling` (`Layout/MobileChatModal.js`) | `/api/chatter/` (+ `/api/chatroom/` on open) |
| **Mobile notifications modal** | 2 minutes while open | `usePolling` (`Layout/MobileNotificationsModal.js`) | `/api/notifications/` |

All polling stops when the user is inactive for 10 minutes or the tab is hidden, and fetches at once when they come back. The mobile modals also stop after a failed load, until Retry works.

---

## Collapse-Aware Polling

Nodelets stop polling while collapsed, and fetch at once when expanded. Chatterbox also stops when public chatter is off.

```javascript
const MyNodelet = (props) => {
  usePolling(loadData, INTERVAL_MS, { isOpen: props.nodeletIsOpen })
}
```

`loadData` needn't be memoized: the hook calls the one from the latest render. The first load isn't its job; most nodelets come with the page's data. Options: `enabled: false` to poll not at all (guests in New Writeups), `idleEveryMs` for a slower pace after a minute without activity (chatter).

---

## Chatter-Specific Features

The `useChatterPolling` hook includes additional features:

### Incremental Updates

Uses `since` parameter to fetch only new messages:
```
GET /api/chatter/?since=1703000000&room=0
```

### Room Change Detection

Immediately refreshes when user changes chat rooms instead of waiting for next poll.

### Active/Idle Interval

Polls faster when user is recently active (interaction in last 60s → 45s) vs not (2m).

---

## Background Request Header

All polling requests use the `X-Ajax-Idle` header to prevent updating the user's `lastseen` timestamp:

```javascript
fetch('/api/chatter/', {
  headers: {
    'X-Ajax-Idle': '1'
  }
})
```

Without this, background polling would make users appear constantly active.

**Backend check**: `Everything::Request` user resolution (`$self->param('ajaxIdle') || $ENV{HTTP_X_AJAX_IDLE}` skips the lastseen update). Under PSGI, `app.psgi` copies `HTTP_*` headers into a localized `%ENV`, so the header still works.

---

## Related Files

| File | Purpose |
|------|---------|
| `react/hooks/useActivityDetection.js` | Shared activity detection hook |
| `react/hooks/useActivityDetection.test.js` | Hook tests |
| `react/hooks/usePolling.js` | The timer, its pauses and catching up |
| `react/hooks/useChatterPolling.js` | Chatter polling hook |
| `react/hooks/useOtherUsersPolling.js` | Other users polling hook |
| `react/components/Nodelets/Chatterbox.js` | Uses useChatterPolling |
| `react/components/Nodelets/OtherUsers.js` | Uses useOtherUsersPolling |
| `react/components/Nodelets/Messages.js` | Uses usePolling |
| `react/components/Nodelets/Notifications.js` | Uses usePolling |
| `react/components/Nodelets/NewWriteups.js` | Uses usePolling |

---

*Last verified: 2026-12-26*
