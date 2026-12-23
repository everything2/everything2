# Halloween Costume System

**Last verified**: 2026-12-19

## Overview

The Halloween Costume System allows users to temporarily change their display name during the Halloween period. Users can purchase a "costume" (an alternate display name) that appears in the Other Users nodelet instead of their real username.

## Active Period

The Halloween system (`Application::inHalloweenPeriod()`, server-local time, which is UTC) is active from **October 25 through November 2** each year. This gives users time to:
- Purchase costumes before Halloween
- Enjoy costumes on Halloween night (October 31)
- Continue wearing costumes for a couple days after

### Testing Override

For development and testing, set `force_halloween_mode` to `1` in the configuration:

```json
{
  "force_halloween_mode": 1
}
```

This overrides the date check and enables all Halloween features regardless of the current date.

## User Features

### The Costume Shop (`/title/The Costume Shop`)

- **Location**: Accessible year-round, but only functional during Halloween period
- **Cost**: 30 GP (free for admins)
- **Restrictions**:
  - Maximum 40 characters
  - `[ ] < > &` characters are silently stripped
  - Cannot use an existing username as a costume name
  - One costume per user at a time

### What Costumes Change

All of these follow `inHalloweenPeriod()` through `Application::costume_name()`:

1. **Other Users Nodelet** (and the phone's Users tab): your costume name appears instead of your username
2. **Chatterbox** (desktop nodelet and the phone's Chat drawer): your chatter shows your costume as the sender (#4673). The chatter API adds `costume` to the message's `author_user`; `ChatAuthor.js` shows it.
3. **Universal Message XML Ticker**: room messages show the costume as the sender name
4. **Links still work**: clicking the costume name still links to your actual user profile

The Universal Message JSON Ticker shows real names.

### What Costumes Don't Change

- Your homenode/profile page title
- Your byline on writeups
- Your name in private messages
- Search results
- Any administrative functions

## Staff Features

### Costume Remover (`/title/Costume Remover`)

Editors can remove abusive costumes from users. The node is an `oppressor_superdoc` (editor-gated by type, #4874), the API re-checks `isEditor`, and The Costume Shop links editors and admins to it:
- Sends an automatic Klaproth message warning the user
- (No moderation log entry is written — earlier docs claimed one; `remove_costume` does not log)

## Technical Implementation

### Data Storage

Costumes are stored in the user's VARS:

```perl
$VARS->{costume} = "Spooky Ghost";  # The costume display name
$VARS->{treats} = 0;                # Reset on costume purchase (legacy)
```

### Key Files

| File | Purpose |
|------|---------|
| `ecore/Everything/Application.pm` | `inHalloweenPeriod()` - centralized date check |
| `ecore/Everything/Page/the_costume_shop.pm` | Costume Shop page |
| `ecore/Everything/API/costumes.pm` | Buy/remove costume endpoints |
| `ecore/Everything/PureGates.pm` (`costume_remover`) | Editor costume removal tool |
| `react/components/Documents/TheCostumeShop.js` | React frontend |
| `react/components/Documents/CostumeRemover.js` | React costume remover |

### API Endpoints

#### POST `/api/costumes/buy`

Purchase a costume.

**Request:**
```json
{
  "costume": "Spooky Ghost"
}
```

**Response:**
```json
{
  "success": 1,
  "message": "You're now dressed as \"Spooky Ghost\"!",
  "newCostume": "Spooky Ghost",
  "newGP": 70
}
```

**Errors:**
- Shop is closed (not Halloween period)
- Costume name empty or too long
- Costume name conflicts with existing username
- Not enough GP

#### POST `/api/costumes/remove`

Remove a user's costume (editors only).

**Request:**
```json
{
  "username": "baduser"
}
```

**Response:**
```json
{
  "success": 1,
  "message": "Removed costume \"Bad Costume\" from baduser",
  "username": "baduser",
  "oldCostume": "Bad Costume"
}
```

### Display Logic

`Application::costume_name($user, $vars)` returns the costume to show, or `''` outside the Halloween period or when the user has none. It is used by:

- `buildOtherUsersData()`: the Other Users entry's display name
- `getRecentChatter()`: `author_user.costume` on each room message (the chatterbox; `react/components/ChatAuthor.js` renders it, linking to the real user)
- `Everything::Page::universal_message_xml_ticker`: the sender name on room messages

## Configuration

### Everything::Configuration

```perl
# Halloween mode testing - set to 1 to force Halloween features regardless of date
has 'force_halloween_mode' => (isa => 'Bool', is => 'rw', default => 0);
```

### JSON Config Example

```json
{
  "force_halloween_mode": false
}
```

## History

The costume system was one of E2's earliest seasonal features. Originally implemented entirely in Perl embedded in database nodes, it was migrated to:

1. Perl Page/API classes (December 2025)
2. React frontend components (December 2025)
3. Centralized `inHalloweenPeriod()` method (January 2026)

## Related Features

- **`Application::isSpecialDate()`**: date checker for various holidays (`halloween` = Oct 31 only)
- **Treats system**: Legacy Halloween treat-or-trick system (partially deprecated)
