# XP Recalculation System Specification

**Last verified**: 2026-12-19

## Overview

The XP Recalculation system was created in October 2008 to migrate users from the old XP calculation method to a new system. It allows legacy users (who joined before October 29, 2008) to convert their XP to the new formula, with any excess XP converted to GP as a one-time bonus.

## Related Documents

| Document | Type | Purpose |
|----------|------|---------|
| Recalculate XP | Superdoc | User-facing tool to perform XP recalculation |
| Recalculated Users | Oppressor Superdoc | Admin view listing all users who have recalculated |

## Key Data Points

### Magic Numbers

- **Node ID 1960662**: Users with `user_id` greater than this joined after October 29, 2008 and don't need recalculation
- **Node ID 1959368**: The Recalculate XP superdoc node
- **Node ID 1960696**: The Recalculated Users oppressor superdoc node

### XP Formula Constants

```
Writeup Bonus: 5 XP per writeup
Cool Bonus: 20 XP per C! received
```

### New XP Calculation Formula

```
newXP = (writeupCount * 5)
      + (upvotes + upcache + heavenTotalReputation)
      + ((coolCount + coolcache + NodeHeavenCoolCount) * 20)
```

Where:
- `writeupCount` = Total active writeups by user
- `upvotes` = Upvotes received on current drafts
- `upcache` = Cached upvotes from deleted content (from `xpHistoryCache`)
- `heavenTotalReputation` = Sum of reputation from Node Heaven writeups
- `coolCount` = C!s on current content
- `coolcache` = Cached C!s from deleted content (from `xpHistoryCache`)
- `NodeHeavenCoolCount` = C!s on content in Node Heaven

The `heaven` table is empty in prod and nothing writes to it any more (deleted writeups go to `tomb`), so both Node Heaven terms are 0 in practice. #4204 retires the table and its readers, including the two queries here (`Page/recalculate_xp.pm` and `API/xp.pm`).

## Database Tables

### `xpHistoryCache`

Stores cached voting history for users who haven't recalculated yet:

| Column | Type | Description |
|--------|------|-------------|
| `xpHistoryCache_id` | int | User ID (FK to user) |
| `upvotes` | int | Accumulated upvotes from deleted content |
| `cools` | int | Accumulated C!s from deleted content |

This table is:
- **Updated** when drafts are deleted (via `draft_delete` maintenance function)
- **Deleted** when user recalculates their XP (entry removed after recalculation)
- **Only populated** for users with `user_id < 1960662` (joined before Oct 29, 2008)

### `user` table fields

| Field | Description |
|-------|-------------|
| `experience` | Current XP total |
| `GP` | Current GP total |

### `setting` table (user vars)

| Variable | Description |
|----------|-------------|
| `hasRecalculated` | Set to 1 after user recalculates (prevents re-running) |

## Access Control

### Recalculate XP (superdoc)

- **Available to**: Users who joined before October 29, 2008
- **Restricted if**: `hasRecalculated` var is already set to 1
- **Admin override**: Admins can recalculate any user's XP by passing `username` to the API. For an admin targeting *another* user, the cutoff and `hasRecalculated` checks are **not** applied (`API::xp::recalculate` only enforces them on self-recalculation).

### Recalculated Users (oppressor_superdoc)

- **Available to**: Editors only (oppressor_superdoc type; enforced by node read permissions — `Page::recalculated_users` has no in-code gate)
- **Purpose**: Audit trail of who has recalculated

## Workflow

### User Flow

1. User visits Recalculate XP page
2. System checks eligibility:
   - Must have joined before Oct 29, 2008 (`user_id <= 1960662`)
   - Must not have `hasRecalculated = 1` in vars
3. System displays:
   - Current XP
   - Writeup count
   - Upvotes received
   - C!s received
   - Calculated new XP
   - Bonus GP (if current XP > new XP)
4. User confirms with checkbox
5. System:
   - Logs the action to security log
   - Adjusts XP: `adjustExp($user, -currentXP)` then `adjustExp($user, newXP)`
   - Sets `hasRecalculated = 1`
   - Deletes user's `xpHistoryCache` entry
   - If bonus: Adds `(oldXP - newXP)` to user's GP

### Admin Flow

Admins (`user.admin` in React) can recalculate other users by:
1. Entering a username in the target-user field
2. React POSTs `/api/xp/stats` `{ username }` and displays that user's stats
3. Confirmation → `POST /api/xp/recalculate` `{ username, confirmed: 1 }`

### Request flow

- Initial page data: `Everything::Page::recalculate_xp::buildReactData` returns `recalculateXp` (eligibility + the viewer's own stats).
- `POST /api/xp/stats` → `get_stats` (self, or `username` if admin)
- `POST /api/xp/recalculate` → `recalculate` (requires `confirmed`)

Note: `_get_user_stats` is duplicated in `Page/recalculate_xp.pm` and `API/xp.pm`; keep them in sync if the formula changes.

## Maintenance Integration

### `draft_delete` function

When a draft/writeup is deleted, the `draft_delete` maintenance function:

1. Checks if author joined before Oct 29, 2008 (`author_user < 1960662`)
2. If so, retrieves current `xpHistoryCache` for that user
3. Deletes the node's `vote` and `coolwriteups` rows, deriving upvotes from vote count + reputation
4. `sqlUpdate`s `xpHistoryCache` with accumulated totals (update only — no row is inserted, so it is a no-op once the user has recalculated and their row was deleted)

This ensures that even deleted content's votes count toward the recalculation.

## SQL Queries Used

### Get users who have recalculated

```sql
SELECT user.user_id, user.experience
FROM setting, user
WHERE setting.setting_id = user.user_id
AND setting.vars LIKE '%hasRecalculated=1%'
```

### Get writeup count

```sql
SELECT COUNT(*)
FROM node, writeup
WHERE node.node_id = writeup.writeup_id
AND node.author_user = $uid
```

### Get upvotes on drafts

```sql
SELECT COUNT(vote_id) FROM vote WHERE weight > 0 AND vote_id = ?
```

### Get Node Heaven reputation total

```sql
SELECT SUM(heaven.reputation) AS totalReputation
FROM heaven
WHERE heaven.type_nodetype = 117
AND heaven.author_user = $uid
```

### Get cool count

```sql
SELECT COUNT(*)
FROM node
JOIN coolwriteups ON node_id = coolwriteups_id
WHERE node.author_user = $uid
```

### Get Node Heaven cool count

```sql
SELECT COUNT(*)
FROM coolwriteups, heaven
WHERE coolwriteups_id = node_id
AND author_user = $uid
```

## Security Considerations

- All recalculations are logged via `$APP->securityLog(SECLOG_XP_RECALC, ...)` (actor = requesting user, subject = target)
- Users can only recalculate once (`hasRecalculated` flag)
- Confirmation checkbox required before execution
- Gods have override capability for admin purposes
- `API::xp::recalculate` runs one spend at a time per member (`Everything::API::one_spend_at_a_time`, #4833), so its XP/GP adjustments read fresh balances

## Current Status

This feature is essentially **frozen functionality** - it was designed for a one-time migration in 2008. The system still works but:

- New users (post-2008) cannot use it
- Most legacy users have likely already recalculated
- The `xpHistoryCache` maintenance continues for remaining legacy users

It is unrelated to everyday vote XP. Since #4865 an upvote again gives the writeup's author 1 XP (taken back if the vote becomes a downvote) and a new vote has a chance of 1 GP for the voter, both in `Application::reward_vote` (called from `record_vote`); `jobs/job_backfill_vote_xp.pl` is the one-time catch-up for upvotes cast while that reward was missing (#4880). Neither touches `xpHistoryCache` or `hasRecalculated`.

## Migration Notes (COMPLETE)

The React migration is **done**:

1. **Recalculate XP** — React component `react/components/Documents/RecalculateXp.js` + `ecore/Everything/Page/recalculate_xp.pm`, backed by `Everything::API::xp` (`POST /api/xp/stats`, `POST /api/xp/recalculate`).
2. **Recalculated Users** — React component `react/components/Documents/RecalculatedUsers.js` + `ecore/Everything/Page/recalculated_users.pm`.

The original migration considerations were honored:
- Eligibility checks preserved (`$CUTOFF_NODE_ID = 1960662` in `API/xp.pm`; `hasRecalculated` guard).
- Security logging maintained (`Everything::SecurityLog`).
- Confirmation workflow kept in the React UI.
- The `xpHistoryCache` logic in `draft_delete` remains in `Everything::Delegation::maintenance`.

---

*Last verified: 2026-12-19*
