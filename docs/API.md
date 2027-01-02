# Everything2 API Specification

Everything2 needs to evolve to keep up with the times. We've lived with the early 2000s era limitations of the Everything Engine as put together by the Everything Development Company, and a small army of volunteer coders has kept it moving and alive for some time. In order to move to the next level of usability and to embrace the mobile revolution that is now approximately half of our traffic, we need to move to a modern achitecture.

As a part of the future API-driven nature of the site, we need to start abstracting features away into APIs that a richer front-end can drive. I've all but settled on [React.js](http://reactjs.com/), Facebook's front-end framework for fast and responsive UIs. While a UI rewrite is not needed as a part of the API-ification, it is an easy way to start exercising the consumption part of the API and get feedback. It will also as a consequence, start to make the site more responsive as the features come in.

## API religion

* All E2 APIs will be available at https://everything2.com/api/$api. 
* APIs are versioned. To request a specific version of the API, send the accept header: ````Accept: application/vnd.e2.v$version+json````. Versions are all non-decimal numeric numbers. All APIs start at version 1 unless otherwise specified
* API requests that are not versioned are always assumed to be the current version.
* APIs will only be versioned if the fundamental agreements change. We will NOT increment the version if additional fields are returned. You cannot assume that the presence of keys not in your version will break.
* Objects are listed as their plural format and follow the general form: ````/api/$object/$id````
* Objects will embed both the node_id and the title for foreign keys for ease of display
* POSTS accept either JSON-encoded content (application/json) or Form-encoded content with the full JSON payload encoded as the data parameter: (application/x-www-form-urlencoded). 
* While in beta, only authorized API developers will have access to the APIs
* After beta has been eliminated, rate limiting will be imposed. Likely this is 5,000 requests in an hour, measured in 5 minute buckets.
* API endpoints are case-sensitive, which means calls to /API/ will correctly return a 404.

## Return codes and content

Successful APIs will always return 200 OK and well-formed JSON. If you pass a ````Accept-Encoding: gzip```` header, the server may at its discretion compress the output.

Content should always be assumed to be UTF-8 encoded.

**Error convention:** handler-level errors (validation failures, permission denials, "not found") are returned as **HTTP 200** with a JSON body of the form `{"success": 0, "error": "..."}` (some endpoints add `message`, `code` or `state`). Clients should check `success`, not the status code. Newer controllers follow this strictly; some older ones still answer with 4xx/5xx statuses (with or without a JSON body), and those are noted per endpoint below. A few statuses come from the framework rather than the handler:

* **401** — endpoints wrapped by the base-class guest/editor/developer guards reject the caller with an empty 401 before the handler runs.
* A JSON body that doesn't parse, or isn't an object, is read as an empty one, so the handler answers with its own "X is required" error. (The usergroup member actions take a list.)
* A form body that doesn't parse (a multipart one with no boundary, for example) is read as having no fields.
* **200, `{"success": 0, "error": "This only answers POST"}`** — the address is right and the method isn't: each route names the method it answers.
* **405** — no route matched the path (also returned by the `/api/nodes`-family when an id doesn't resolve to a node).
* **400 / 410** — an unsupported API version was requested via the `Accept` header (see below).
* Requests a browser labels (Fetch Metadata) as coming from another origin, or as a navigation/subresource load rather than a fetch/XHR/beacon, are refused, and so are unlabelled ones whose `Origin` isn't the address they were sent to, with `{"success": 0, "error": "API requests must be made by the site itself"}`.
* While the site is in maintenance mode, every API path is answered with 405.
* Endpoints that spend from the caller's own balances (GP, C!s, votes, eggs, tokens: `bounties`, `chatter`, `cool`, `costumes`, `e2_penny_jar`, `giftshop`, `sanctify`, `vote`, `wheel`, `xp`) run one at a time per member (the `one_at_a_time` guard). A request that can't start within ~10 seconds because another is still running gets `{"success": 0, "error": "Still working on your last request. Please try again."}`.

## Node references

All node references from inside another node are JSON objects containing two fields, regardless of type:
* **node_id** The internal node signifier id
* **title** The user-displayable title. The client is responsible for HTML-encoding it.
* **type** A user-readable type which eventually maps to an API endpoint which you can use to make further requests against it

Being able to see a node_id doesn't mean that you can request the displayable page for it.

If a node reference in the database is broken, you will see the following construct:
````{"node_id": 0, "title": "(unknown)", "type": "(unknown)"}````

There is no node_id 0, so you can key off of that to know that something is broken. The client should be able to handle that gracefully. In places inside of the data model where there is simply no reference in the database, the key won't be returned.

## Dates

All dates are encoded in ISO format:

YYYY-MM-DDT-HH:MM:SSZ

All times are in UTC

### Return codes:

No other content is expected to be returned in any situation other than 200 OK. (Historical list below; see the error convention above for current practice.)

* 200 OK,  Request was successful, JSON follows
* 400 BAD REQUEST, The server did not understand the API call or did not have the proper parameters POSTed to it.
* 401 UNAUTHORIZED, The request is not available to users that are not logged in
* 403 FORBIDDEN, The logged in user account does not have the proper permissions on that object and action
* 404 NOT FOUND, The user requested an object which doesn't have a corresponding database entry
* 405 UNIMPLEMENTED, The API path that was specified does not match a valid route
* 410 GONE, The version of the API you requested is no longer available, but the path is valid.

## Retiring old interfaces

During the rapid development period, we may be changing the APIs, but we will be updating this document in git as much as possible. APIs with a version of 1 (beta) are not stable and should be consumed with caution.

# API Catalogue

## Test Coverage Overview

This section documents the automated test coverage for each API endpoint. Coverage indicates how many endpoints have dedicated test suites verifying their functionality.

> **Note:** This catalogue is hand-maintained and may lag the code. There are currently **177** controller modules under `ecore/Everything/API/`. The coverage table below was last reconciled when there were 54 and does not enumerate every newer controller; the endpoint sections further down were re-checked against every `routes()` on 2026-12-19 and cover every routed controller (newer page-backing controllers are summarized in compact tables near the end). The authoritative list is `perl tools/api-routes.pl` (in the container): every address, the method it answers and its handler, from each controller's `routes()`. `tests/fixtures/api-routes.json` is the same list, which `react/apiCalls.test.js` checks every call in the client against.

**Last verified**: 2026-12-19 (every route in `ecore/Everything/API/*.pm` matched to an entry below; nothing listed that no longer routes)

| API Module | Endpoints | Tested | Coverage | Test File |
|------------|-----------|--------|----------|-----------|
| **Core User & Content** |
| Sessions | 3 | 3 | ✅ 100% | [t/002_sessions_api.t](../t/002_sessions_api.t) (41 tests, integration) |
| Signup | 1 | 1 | ✅ 100% | [t/063_signup_api.t](../t/063_signup_api.t) (85 tests, MockRequest) |
| Users | 8 | 2 | ⚠️ 25% | [t/048_user_api.t](../t/048_user_api.t), [t/090_cure_infection_api.t](../t/090_cure_infection_api.t) (cure endpoint) |
| User Search | 1 | 1 | ✅ 100% | [t/069_user_search_api.t](../t/069_user_search_api.t) (MockRequest) |
| Usergroups | 10 | 4 | ⚠️ 40% | [t/004_usergroups.t](../t/004_usergroups.t) (create, add, remove, leave) |
| Writeups | 7 | 7 | ✅ 100% | [t/056_writeups_api.t](../t/056_writeups_api.t) (33 tests, MockRequest) |
| E2nodes | 7 | 7 | ✅ 100% | [t/061_e2nodes_api.t](../t/061_e2nodes_api.t) (23 tests, MockRequest) |
| E2node | 8 | 8 | ✅ 100% | [t/072_e2node_api.t](../t/072_e2node_api.t) (101 tests, MockRequest) - firmlinks, repair, orderlock, title, lock, reorder, softlinks |
| Nodes | 7 | 2 | ⚠️ 29% | [t/022_nodes_api_clone.t](../t/022_nodes_api_clone.t), [t/025_nodes_api_delete.t](../t/025_nodes_api_delete.t) |
| **Editor Features** |
| Drafts | 7 | 7 | ✅ 100% | [t/065_drafts_api.t](../t/065_drafts_api.t) (with real users) - list, get, create, update, delete, search, publish |
| Autosave | 5 | 5 | ✅ 100% | [t/074_autosave_api.t](../t/074_autosave_api.t) (45 tests, MockRequest) - create, get, delete, restore, history |
| Hide Writeups | 2 | 2 | ✅ 100% | [t/028_hidewriteups_api.t](../t/028_hidewriteups_api.t) (32 tests) |
| Node Notes | 3 | 3 | ✅ 100% | [t/021_nodenotes_api.t](../t/021_nodenotes_api.t) (66 tests) |
| Node Parameter | 3 | 3 | ✅ 100% | [t/081_node_parameter_api.t](../t/081_node_parameter_api.t) (22 tests, MockRequest) - get, set, delete with admin checks |
| Writeup Reparent | 1 | 1 | ✅ 100% | [t/053_writeup_reparent_api.t](../t/053_writeup_reparent_api.t) |
| Weblog | 3 | 3 | ✅ 100% | [t/096_weblog_api.t](../t/096_weblog_api.t), [t/258_weblog_entries.t](../t/258_weblog_entries.t) - available groups, entries, posting/removal |
| **Messaging & Social** |
| Messages | 7 | 7 | ✅ 100% | [t/032_messages_api.t](../t/032_messages_api.t) (37 tests) + integration tests |
| Message Ignores | 4 | 4 | ✅ 100% | [t/059_messageignores_api.t](../t/059_messageignores_api.t) (62 tests, MockRequest) |
| User Interactions | 5 | 5 | ✅ 100% | [t/080_userinteractions_api.t](../t/080_userinteractions_api.t) (24 tests, MockRequest) - unified blocking API (hide_writeups, block_messages) |
| Favorites | 4 | 4 | ✅ 100% | [t/089_favorites_api.t](../t/089_favorites_api.t) (MockRequest) - favorite/unfavorite users |
| Notifications | 2 | 2 | ✅ 100% | [t/040_notifications_api.t](../t/040_notifications_api.t) + integration tests |
| Personal Links | 4 | 4 | ✅ 100% | [t/033_personallinks_api.t](../t/033_personallinks_api.t) (18 tests) |
| **Chat & Rooms** |
| Chatroom | 3 | 3 | ✅ 100% | [t/035_chatroom_api.t](../t/035_chatroom_api.t) |
| Chatter | 2 | 2 | ✅ 100% | [t/038_chatter_api.t](../t/038_chatter_api.t) + [t/027_chatterbox_cleanup.t](../t/027_chatterbox_cleanup.t) |
| Spamcannon | 1 | 1 | ✅ 100% | [t/052_spamcannon_api.t](../t/052_spamcannon_api.t) (bulk messaging) |
| Bouncer | 1 | 1 | ✅ 100% | [t/076_bouncer_api.t](../t/076_bouncer_api.t) (MockRequest) - bulk room management |
| **Voting & Reputation** |
| Vote | 1 | 1 | ✅ 100% | [t/064_vote_api.t](../t/064_vote_api.t) (37 tests, security-focused) |
| Cool | 3 | 3 | ✅ 100% | [t/062_cool_api.t](../t/062_cool_api.t) (MockRequest) |
| Cool Archive | 1 | 1 | ✅ 100% | [t/077_cool_archive_api.t](../t/077_cool_archive_api.t) (MockRequest) - browse, filter, paginate |
| Page of Cool | 2 | 2 | ✅ 100% | [t/083_page_of_cool_api.t](../t/083_page_of_cool_api.t) (14 tests, MockRequest) - coolnodes list, endorsements |
| Reputation | 1 | 1 | ✅ 100% | [t/068_reputation_api.t](../t/068_reputation_api.t) (MockRequest) - vote analysis with permission checks |
| Levels | 1 | 1 | ✅ 100% | [t/067_levels_api.t](../t/067_levels_api.t) (MockRequest) - level ranges, user level indicator |
| **Polls** |
| Poll | 2 | 2 | ✅ 100% | [t/034_poll_api.t](../t/034_poll_api.t) (62 tests) |
| Poll Creator | 1 | 1 | ✅ 100% | [t/084_poll_creator_api.t](../t/084_poll_creator_api.t) (17 tests, MockRequest) - create with validation |
| Polls | 3 | 3 | ✅ 100% | [t/070_polls_api.t](../t/070_polls_api.t) (65 tests, MockRequest) - list, set_current, delete with admin checks |
| **User Preferences & Settings** |
| Preferences | 4 | 4 | ✅ 100% | [t/029_preferences_api.t](../t/029_preferences_api.t) (50 tests)  |
| Developer Vars | 1 | 1 | ✅ 100% | [t/024_developervars_api.t](../t/024_developervars_api.t) (23 tests) OR [t/058_developervars_api.t](../t/058_developervars_api.t) (11 tests, MockRequest) **DUPLICATE** |
| Nodelets | 2 | 2 | ✅ 100% | [t/082_nodelets_api.t](../t/082_nodelets_api.t) (19 tests, MockRequest) - get/update nodelet order |
| **Discovery & Search** |
| New Writeups | 1 | 1 | ✅ 100% | [t/313_new_writeups_lists.t](../t/313_new_writeups_lists.t) |
| Between the Cracks | 1 | 1 | ✅ 100% | [t/075_betweenthecracks_api.t](../t/075_betweenthecracks_api.t) (MockRequest) - neglected writeups search |
| Trajectory | 1 | 1 | ✅ 100% | [t/085_trajectory_api.t](../t/085_trajectory_api.t) (12 tests, MockRequest) - site statistics by month |
| **Admin & Moderation** |
| Admin | 11 | 4 | ⚠️ (table predates 7 newer routes) | [t/051_admin_api.t](../t/051_admin_api.t) (admin node editing) |
| System Utilities | 1 | 1 | ✅ 100% | [t/060_systemutilities_api.t](../t/060_systemutilities_api.t) (11 tests, MockRequest) |
| Superbless | 4 | 4 | ✅ | [t/097_superbless_api.t](../t/097_superbless_api.t) |
| Suspension | 3 | 3 | ✅ 100% | [t/071_suspension_api.t](../t/071_suspension_api.t) (50 tests, MockRequest) - get/suspend/unsuspend with permission checks |
| Easter Eggs | 1 | 1 | ✅ 100% | [t/079_easter_eggs_api.t](../t/079_easter_eggs_api.t) (MockRequest) - admin bestow feature |
| Teddy Bear | 1 | 1 | ✅ | [t/098_teddybear_api.t](../t/098_teddybear_api.t) |
| List Nodes | 1 | 1 | ✅ 100% | [t/078_list_nodes_api.t](../t/078_list_nodes_api.t) (MockRequest) - node listing by type |
| Node Vars | 4 | 4 | ✅ 100% | [t/088_nodevars_api.t](../t/088_nodevars_api.t) (26 tests, MockRequest) - admin CRUD for node settings/vars |
| **Other** |
| Gift Shop | 10 | 10 | ✅ 100% | [t/049_giftshop_api.t](../t/049_giftshop_api.t) (20 tests, MockRequest) - stars, votes, chings, eggs, tokens, topic |
| Wheel | 1 | 1 | ✅ 100% | [t/045_wheel_api.t](../t/045_wheel_api.t) |
| Tests | 1 | 1 | ✅ 100% | [t/003_api_versions.t](../t/003_api_versions.t) (8 tests - version testing) |
| Catchall | 0 | 0 | ⚠️ N/A | Empty placeholder module |
| Writeuptypes | 1 | 1 | ✅ | [t/132_writeuptypes_api.t](../t/132_writeuptypes_api.t) |

**Current coverage (2026-12-23):** every controller module has some Perl test, and 97 are requested through the real route (`Plack::Test`/HTTP), many of them only to check who's allowed in. The rest use `t/lib/MockRequest.pm` alone. The per-module rows above are a historical reconciliation from when there were 54 modules; for the current gaps and where to add tests next, see [test-coverage-worklist.md](test-coverage-worklist.md).

**Test Infrastructure:**
- [t/001_api_routing.t](../t/001_api_routing.t) - General API routing (2 tests)
- [t/018_api_content_encoding.t](../t/018_api_content_encoding.t) - Content-Encoding headers
- [t/lib/MockUser.pm](../t/lib/MockUser.pm) - Shared mock user class
- [t/lib/MockRequest.pm](../t/lib/MockRequest.pm) - Shared mock request class (supports query_params, VARS, param())

### Recent Test Additions (December 2025)

| Test File | API | Tests | Description |
|-----------|-----|-------|-------------|
| t/067_levels_api.t | levels | ~20 | Level ranges, user level indicator, max limits |
| t/068_reputation_api.t | reputation | ~25 | Vote analysis with author/voter/admin permissions |
| t/069_user_search_api.t | user_search | ~15 | Username search, pagination, visibility rules |
| t/070_polls_api.t | polls | 65 | Poll listing, status filter, set_current, delete |
| t/071_suspension_api.t | suspension | 50 | User suspension with admin permission checks |
| t/072_e2node_api.t | e2node | 101 | Firmlinks, repair, orderlock, title, lock, reorder, softlinks |
| t/074_autosave_api.t | autosave | 45 | Draft autosave CRUD with history |
| t/075_betweenthecracks_api.t | betweenthecracks | ~15 | Neglected writeup discovery |
| t/076_bouncer_api.t | bouncer | ~15 | Bulk chat room management |
| t/077_cool_archive_api.t | cool_archive | ~20 | Cool history browsing |
| t/078_list_nodes_api.t | list_nodes | ~15 | Node type listing |
| t/269_list_nodes_types.t | list_nodes | 21 | Types offered per role; per-node read rules (real route) |
| t/079_easter_eggs_api.t | easter_eggs | ~12 | Admin easter egg bestowing |
| t/080_userinteractions_api.t | userinteractions | 24 | Unified user blocking (hide_writeups, block_messages) |
| t/081_node_parameter_api.t | node_parameter | 22 | Node parameter CRUD with admin checks |
| t/082_nodelets_api.t | nodelets | 19 | Nodelet order get/update |
| t/083_page_of_cool_api.t | page_of_cool | 14 | Cool nodes list, editor endorsements |
| t/084_poll_creator_api.t | poll_creator | 17 | Poll creation with validation |
| t/085_trajectory_api.t | trajectory | 12 | Site trajectory statistics |
| t/088_nodevars_api.t | nodevars | 26 | Admin CRUD for node settings/vars |

**Notes:**
- Two test files exist for developervars (t/024 and t/058)
- All remaining untested APIs are low priority (admin/fun features)

---

**Modernization Status**: ✅ No legacy `command_post` patterns remain. Every controller declares a `routes()` table, and the router in `Everything::API` does the rest:

```perl
sub routes {
  return {
    'GET /'              => 'list',
    'POST /'             => 'create',
    'GET /:id'           => 'one',           # a number; so is any name ending in _id
    'DELETE /:id'        => 'remove',
    'GET /by/:name'      => 'by_name',       # anything without a slash
    'GET /lookup/*title' => 'lookup',        # the rest of the path
  };
}
sub one { my ($self, $REQUEST, $id) = @_; ... }
```

A fixed word goes before a number, that before a name, and `*rest` last, whatever order they're written in. One handler does one thing: it never asks which method it was called with. What changes something is never a GET. A table with a handler that isn't there, or the same address twice, stops the site from starting, so tests find it. After changing one, make `tests/fixtures/api-routes.json` again (`perl tools/api-routes.pl --json`; `t/526_api_routes.t` says when it's out of date).

## Node requests

**Test Coverage: ⚠️ 14%** (1/7 endpoints tested - clone only)

The node requests form is good for looking up particular node_ids, but does not have actions on it.

Looking up the a node_id under a wrong type API throws a 404 NOT FOUND; for instance, looking up a user under /api/usergroups. An id that doesn't resolve to any node returns 405 (UNIMPLEMENTED) for `/:id`, `/:id/action/update` and `/:id/action/delete`; `/:id/action/update` answers a wrong-type id with HTTP 200 `{success: 0, error: "not_found"}`.

The same base controller backs `/api/users`, `/api/usergroups`, `/api/writeups`, `/api/e2nodes` and `/api/nodegroups`; each subclass adds its own routes (documented in its section).

A user's JSON (`/api/nodes/:id`, `/api/users/:id`, the homenode) lists their `groups` and `categories` as the viewer may see them: guests see only staff-group memberships (gods, Content Editors, edev), and a member's "Don't list my usergroups / categories on my homenode" settings (`hidehomenodeUG` / `hidehomenodeUC`) hide them from everyone but that member and admins (#4659).

### /api/nodes

Always returns UNIMPLEMENTED

### /api/nodes/create

Generic creation is switched off on `/api/nodes` (returns 405). Subclasses with creation enabled (`e2nodes`, `usergroups`) accept a JSON body, keep only whitelisted fields plus `title`, and check the node type's create permission (401 for guests, 403 if not permitted). For creating an arbitrary node type by name, see `POST /api/node/create`.

### /api/nodes/:id

Returns the readable form of a node. Always the following items:

* **node_id** The unique identifier of the object
* **author** A node reference of the creator of the object
* **createtime** ISO formatted date of when the node was created
* **type** Human readable version of the type. Pluralize to find the right API
* **title** The title of the node

Different types contain additional information.

### /api/nodes/:id/action/delete

Deletes the node if the user has permission to do so.

Returns 403 FORBIDDEN if the user does not have permission

Returns 405 if the node does not exist

On success returns a hash with one key:
* **deleted**: The node_id of the removed node 

A discussion or comment goes with its replies, a writeup is unpublished first, and deleting a member is written to the security log.

Refused with 200 `{success: 0, error}` for a node marked undeletable (`prevent_nuke`), for an e2node that has writeups or is part of a firm link, and, on the endpoints for one type (`/api/e2nodes`, `/api/usergroups` and so on), for a node of another type (`not_found`)

### /api/nodes/:id/action/update

In-place editing is only available on `/api/writeups/:id/action/update` (the subclass's `UPDATE_ALLOWED` flag; `/api/nodes`, `users`, `usergroups`, `e2nodes` and `nodegroups` have it off). Usergroup descriptions change through `/api/usergroups/:id/action/description`.

Each refusal is HTTP 200 with `{success: 0, error}`:

* `login_required` - signed out
* `not_supported` - the API has no in-place edit
* `not_found` - the node isn't of the API's type (e.g. a category id sent to `/api/writeups`)

Returns 403 FORBIDDEN if the user may not edit the node, and 405 if it does not exist.

On success, returns the json display of the newly updated node

The fields that are allowed to be updated work on a whitelist system defined by each node class's `field_whitelist`:

* **writeups** - doctext, wrtype_writeuptype, notnew, parent_e2node. A writeup can't be moved by editing it: a changed `parent_e2node` returns `{success: 0, error: "parent_change_not_allowed"}`. Changing to an editor-only writeup type as a non-editor returns `{success: 0, error: "writeuptype_not_allowed"}`; an unknown type id returns `invalid_writeuptype`. A successful type change also retitles the writeup to "<e2node> (<type>)".

### /api/nodes/:id/action/clone

**POST, admin-only endpoint**

Creates a complete copy of the specified node with a new title. Only administrators can clone nodes.

**Required POST data:**
* **title** - The title for the cloned node (must be unique)

**Returns:**

* **200 OK** - Clone successful
  * **message** - Success message
  * **original_node_id** - The node_id of the source node
  * **original_title** - The title of the source node
  * **cloned_node_id** - The node_id of the newly cloned node
  * **cloned_title** - The title of the newly cloned node
  * **cloned_node** - Full JSON display of the cloned node

* **400 BAD REQUEST** - Missing or empty title in request
  * **error** - Error message

* **403 FORBIDDEN** - User is not an administrator
  * **error** - "Only administrators can clone nodes"

* **405** - Node does not exist (no body)

* **409 CONFLICT** - A node with the specified title already exists
  * **error** - "A node with this title already exists"

* **500 INTERNAL SERVER ERROR** - Clone operation failed
  * **error** - Error message

**Example:**
```json
POST /api/nodes/123456/action/clone
{
  "title": "Clone of My Document"
}

Response (200 OK):
{
  "message": "Node cloned successfully",
  "original_node_id": 123456,
  "original_title": "My Document",
  "cloned_node_id": 789012,
  "cloned_title": "Clone of My Document",
  "cloned_node": {
    "node_id": 789012,
    "title": "Clone of My Document",
    "type": "document",
    ...
  }
}
```

**Implementation Notes:**
- Clones all node data fields except node_id, type, group, and title
- The cloned node receives a new node_id
- The cloning user becomes the creator of the cloned node
- This operation preserves all content and metadata from the original node

### /api/nodes/lookup/:type/:title

Looks up the node by type and title. Note that this currently does not properly handle returning multiple nodes of the same title back.

If the title/type combination does not exist, this returns NOT FOUND

If the user cannot read the node details, this returns FORBIDDEN

## Page State

**Test Coverage: ✅** (t/142_pagestate_api.t; the returned contract is pinned by ~229 fixture-backed React component tests)

The full page payload the React app boots from — the `e2` blob, delivered as an API resource instead of being inlined into every server-rendered page. This is Step 2a of the API-driven architecture (see [pagestate-design.md](pagestate-design.md)). It serves the **identical, type-normalized contract** the inline page emits, for every node type.

### GET /api/pagestate

Returns the page payload for a node, rendered **as the current user** (send the session cookie for a logged-in/admin view; otherwise the guest view).

**Addressing the node** — three forms, since the client doesn't always know the node_id:

* **`?node_id=N`** — by id.
* **`?title=T[&type=X]`** — by title; **`type` defaults to `e2node`** (the common title-URL case). E.g. `?title=root&type=user`.
* **`GET /api/pagestate/lookup/:type/:title`** — the same by-name lookup as a path form (mirrors `/api/nodes/lookup/:type/:title`); `:type`/`:title` are URL-encoded segments.
* No addressing params → the site default node (`CONF->default_node`). Chrome is largely node-independent, so the default is fine when you only want the shell.

The **URL-pattern resolution lives in React's client router**, not here. React parses the legacy node-router / Apache URL forms (`/title/X`, `/node/:type/:title`, `/user/X`, `/user/X/writeups/Y`, `/s/X`, …) inline and reduces each to one of the forms above — a `node_id`, or a `type`/`title` (defaulting to `e2node` when no type is implied). This API only needs id or type/title.

**Other parameters:**

* **displaytype** *(optional, default `display`)* — the view to render, e.g. `display`, `edit`, `editvars`, `replyto`, `useredit`. Variant/edit views are auth-gated exactly as the page render is (e.g. editing your own user node, or admin-only views).

**Returns** a single object — the page's `e2` structure. Two conceptual halves (not separate keys; see "future" below):

* **Chrome** — per-user/site shell: `user`, `guest`, `display_prefs`, the nodelet feeds (`newWriteups`, `news`, `randomNodes`, `coolnodes`, `chatterbox`, `epicenter`, …), `pageheader`, etc. Page-independent.
* **Content** — per-node: `contentData` (the node body), `node`, `nodetype`, `nodeCategories`, …
* **`contentData.type`** — the **rendering key**: React's `DocumentComponent` maps it to the view component (e.g. `e2node`, `user`, `welcome_to_everything`, `collaborationEdit`). `None`/absent means the node has no React view for that displaytype.
* **`meta`** — the page `<head>` metadata, so the React app can set the title / canonical / Open Graph / structured data on **client-side navigation** (where there's no server render to emit it). Produced by `Everything::PageMetadata` — the *same* producer `Everything::HTMLShell` renders the server `<head>` from, so the two never diverge. Shape:
  * `title` — the raw (entity-decoded) document title, e.g. `tea by dannye - Everything2` for a writeup or `Cool Archive - Everything2`; the consumer encodes. The heading on the page is the node's own title.
  * `canonical` — absolute canonical URL, the same address the sitemap and our links use (`canonical_url` of the node); the site root for the front pages.
  * `description` — meta description.
  * `robots` — `index,follow`, or `noindex,follow` for the search results page, Permission Denied, e2nodes with no writeups and profiles of members who haven't written anything.
  * `og` — `{ type (`article`|`website`), url, title, description, site_name, image: { url, width, height, alt }, published_time? }`. Dates are ISO 8601, in UTC.
  * `twitter` — `{ card, title, description, image }`.
  * `jsonLd` — the schema.org structured-data object (`@context` + `@graph`: WebSite + WebPage, plus Article/BreadcrumbList for writeups/e2nodes and CollectionPage for categories). The consumer serializes it into a `<script type="application/ld+json">`.

**Type contract:** the payload is type-normalized — integer ids (`node_id`, `user_id`, …) are real integers, never strings (#4152/#4108). `Everything::PageState` makes it, for the page itself and for this endpoint. Captured fixtures (`react/__fixtures__/pagestate/`) are snapshots of this endpoint; `tools/capture-pagestate-fixtures.sh` regenerates them (supports `E2_LOGIN_USER`/`E2_LOGIN_PASS` for authed views).

Always returns **200 OK** (E2 API convention). Errors: `{success: 0, error: "node not found"}` (id/title form), `"unknown type '<type>'"` / `"node not found: <type>/<title>"` (lookup form). Node-level read rules match the page render: a node the user can't read yields the Permission Denied page's payload, and a draft they can't see yields the not-found page's payload. If the node's page controller declines to render for this user (a redirect or other non-200 answer), the response is `{success: 0, error: "not available", status, redirect, login_required}`. `login_required` is 1 when the page needs a signed-in member (`Everything::Security::NoGuest`): `redirect` is then the login page with `?return=/node/<id>`, which brings the visitor back after signing in (#4895).

**Future:** `?lite=1` (not yet implemented) will return the chrome subset only, for clients that reuse it across client-side navigation. That's `viewer_data` in `Everything::PageState`.

## Users

**Test Coverage: ⚠️ partial** ([t/012_users_api.t](../t/012_users_api.t), [t/048_user_api.t](../t/048_user_api.t), [t/090_cure_infection_api.t](../t/090_cure_infection_api.t))

Two controllers: `/api/users` (the node-API subclass: `/:id` plus `lookup` and `confirm`) and `/api/user` (profile actions, dispatched by path + HTTP method).

### /api/users

Always returns UNIMPLEMENTED

### GET /api/users/lookup?username=NAME

Exact-title user lookup. Returns `{success: 1, user_id, username}`, or `{success: 0, error}` for a missing parameter / unknown user.

### GET /api/users/confirm_link

`?user=&action=activate|reset&expiry=`: what the Confirm password page shows for an emailed link before anyone logs in. Anyone may ask; the token isn't sent here.

**Returns** `{success: 1, state}`: `login_required` (the link may be used), `missing_params`, `invalid_action`, `expired` (plus `renewLink`, the page that sends another), `no_user` (plus `signupLink`) or `locked`. `POST /api/users/confirm` makes the same checks again.

### POST /api/users/confirm

Finalizes an account activation or password reset from an emailed token link (replaces the legacy confirm-password form).

**Body:** `{ username, passwd, token, action: "activate"|"reset", expiry, expires? }` (`expires` is the optional "stay logged in" cookie duration).

**Returns** `{success, state}`: `success_activate` (plus `profileUrl`) or `success_reset` on success, which also logs the user in; otherwise `missing_params`, `invalid_action`, `expired`, `no_user`, `locked`, or `login_required`. The human-readable copy for each state lives in React.

### /api/users/:id

Returns all of the items returned by /api/nodes/:id for that id, plus the following:

* **doctext** - The user's homenode text
* **cools_spent** - The number of C!s the user has spent (previously also published as `numcools`; the duplicate `numcools` field was removed in #3957)
* **experience** - The experience of the user
* **GP** - The GP of the user
* **level** - The current level of the user
* **leveltitle** - The title of the level of the user
* **lasttime** - The ISO formatted time when the user was last online
* **bookmarks** - Array of bookmark objects. See the bookmarks API. This key is not shown if there are no bookmarks.
* **numwriteups** - Number of writeups a user has created (0 if none)
* **specialties** - User-inputted text field for "specialties" as listed on homenode
* **missions** - User-inputted text field for "mission drive within everything" as listed on homenode
* **employment** - User-inputted text field for "school/company" as listed on homenode
* **motto** - User-inputted text field for "motto" as listed on homenode
* **is_online** - Whether the user is online. This is mostly used internally to send ONO messages, but could be used for other features in the future
* **message_forward_to** - Node reference to message recipient if this is a chatterbox forward
* **imgsrc** - Homenode image path, if set
* **acctlock** - Node reference to whoever locked the account, if locked; sent to editors and chanops only
* **hidelastseen** / **hidelastnoded** / **hidemsgme** - The user's display-privacy settings (1/0)
* **lastnoded** - `{writeup, e2node}` references for the most recent writeup (omitted when the user hides it)
* **groups** - Node references of usergroup memberships (omitted if none)
* **categories** - Node references of categories the user maintains (omitted if none)

### POST /api/user/edit

Updates a user's profile information. Requires authentication. Users can only edit their own profile unless they are an admin.

Changing **your own** password or email requires `current_password`; without it the response is `{success: false, code: "current_password_required"}`, and a wrong one returns `code: "current_password_incorrect"`. When your own password changes, the response sets a fresh login cookie.

**Your own new email address is confirmed before it's stored** (#4908). After your password, it gets sign up's other checks: a domain on the "known spam domains" setting (`code: "email_spam"`) or a locked account's address (`code: "email_locked"`) is refused with a generic message. An accepted address isn't saved: the response has `email_pending: {email, expiry}`, a link (`/title/Settings?confirm_email=<token>`, valid 48 hours) goes to the new address, and the account keeps its address until the link is followed (`POST /api/user/confirm_email`). Asking again replaces the waiting change; clearing the address, a change of letter case only, and an admin setting someone else's address are stored straight away (and drop any waiting change). The token is random; the account keeps only its SHA-256 (in `user.validationkey`), with the waiting address and expiry in its vars (`pending_email`, `pending_email_expiry`).

Email changes write "Email changes" security log entries (`SECLOG_EMAIL_CHANGE`, #4907): a request, a refusal (spam domain or locked address), and the change itself (an admin's, or a member's once confirmed). Each has who did it, whose account, the old and new **domains** (never the full addresses) and the IP. Only admins see these on the Security Monitor. A change of letter case only isn't logged.

A new email address must be at most 254 characters (`user.email`, #4914) and look like an address; otherwise `code: "invalid_email"` with the reason in `error`. Only a change is checked, so an old stored address that wouldn't pass doesn't block saving other fields; an empty address clears it. A `realname` over 40 characters returns `code: "realname_too_long"`.

**Request Body (JSON):**

```json
{
  "node_id": 123456,
  "realname": "John Doe",
  "email": "john@example.com",
  "passwd": "newpassword",
  "current_password": "oldpassword",
  "user_doctext": "<p>My bio text</p>",
  "mission": "To node everything",
  "specialties": "Writing, coding",
  "employment": "Everything2 Inc",
  "motto": "Node all the things!",
  "remove_image": true,
  "bookmark_remove": [111, 222, 333],
  "bookmark_order": [444, 555, 666]
}
```

**Parameters:**

* **node_id** (required) - The node_id of the user to edit
* **realname** - User's real name
* **email** - User's email address
* **passwd** - New password (leave blank to keep current)
* **current_password** - Required when changing your own password or email
* **user_doctext** - Bio/homenode HTML text
* **mission** - Mission drive within everything
* **specialties** - User's specialties
* **employment** - School/company
* **motto** - User's motto
* **remove_image** - Set to true to remove the user's profile image
* **bookmark_remove** - Array of node_ids of bookmarks to remove
* **bookmark_order** - Array of node_ids in desired display order (reorders bookmarks)

**Response (200 OK):**

```json
{
  "success": true,
  "changes": ["realname", "email", "doctext", "bookmarks_reordered:5"]
}
```

**Error Response (200 OK with success=false):**

```json
{
  "success": false,
  "error": "You can only edit your own profile"
}
```

### POST /api/user/confirm_email

Follows the link sent to a new email address (#4908); Settings calls it when it's opened with `?confirm_email=<token>`. Requires a signed-in member (a guest following the link is sent to sign in first and brought back). Body: `{ "token" }`. When the token is the one sent for the member's waiting change and it hasn't expired, the address is checked again (spam domains, locked accounts), stored, the old address gets a notice, and the link stops working: `{success: 1, state: "confirmed", email}`. Otherwise `{success: 0, state, error}` with `state` one of `none` (nothing waiting), `invalid` (wrong or replaced token), `expired`, `refused`, or `signed_out`.

### POST /api/user/cancel_email_change

Drops the signed-in member's email change that's waiting for confirmation (#4908). `{success: 1}`.

### GET /api/user/karma, GET /api/user/sanctity

A member's karma (Golden Trinkets) or sanctity (Silver Trinkets): your own, or for an admin anyone's. Errors (a guest, a name from someone who isn't an admin, an unknown user) come back as HTTP 200 with `success: 0` and an `error` message; an unknown user also has `state: "no_such_user"`.

**Query Parameters:**

* **username** (admins only) - Whose to look up; your own without it. Underscores may stand for spaces

**Response (200 OK):**

```json
{
  "success": true,
  "username": "johndoe",
  "node_id": 123456,
  "sanctity": 5
}
```

### GET /api/user/available/:username

Checks if a username is available for registration.

**Response (200 OK):**

```json
{
  "available": true,
  "username": "newuser"
}
```

or

```json
{
  "available": false,
  "username": "existinguser"
}
```

A malformed name returns `available: false` with `reason: "invalid_format"`, plus `problem` (the rule it breaks: `empty`, `too_long`, `bad_characters`, `no_letters`, `edge_space`, `double_space` or `mixed_separators`) and a `message` saying it (#4693).

### POST /api/user/upload-image

Uploads a homenode image (`multipart/form-data`, file field `imgsrc_file`; JPEG/PNG/GIF/WebP/HEIC up to 12MB). Logged-in users at level 1+ (or members of the image-privileged group) may upload for themselves unless their homenode-picture privilege is suspended; admins may pass `target_user_id` to upload for someone else. The image is normalized, resized to 200x400 (400x800 above level 4 or for admins), stored, and queued for moderator approval (admin uploads for others skip the queue).

**Returns** `{success: 1, message, imgsrc, imgsrc_url}` or `{success: 0, error}`.

### POST /api/user/cure

**Test Coverage: ✅ 100%** (7/7 tests in t/090_cure_infection_api.t)

**Admin-only endpoint** for curing user infections. Infection is a primitive bot detection mechanism that flags accounts created with suspicious characteristics (e.g., from known bad IPs, or sharing cookies with locked accounts).

**Request body (JSON):**

```json
{
  "user_id": 12345
}
```

**Response (200 OK):**

Success:
```json
{
  "success": true,
  "message": "Infection cured for user SomeUser",
  "username": "SomeUser"
}
```

Error - not admin:
```json
{
  "success": false,
  "error": "Admin access required to cure infections"
}
```

Error - user not infected:
```json
{
  "success": false,
  "error": "User is not infected"
}
```

Error - user not found:
```json
{
  "success": false,
  "error": "User not found"
}
```

## Usergroups

**Test Coverage: ✅** (most actions covered in t/004_usergroups.t)

### /api/usergroups/

Always returns UNIMPLEMENTED

### /api/usergroups/:id

Returns all of the items returned by /api/nodes/:id, plus the following:

* **doctext** - Usergroup description
* **group** - An array of node references of group members

### /api/usergroups/create

Allows a user to create a usergroup if the usergroup nodetype's create permission allows it (admins in practice). Accepts a JSON body:

* **title** (required) - The title of the new usergroup
* **doctext** - The description of the group

Returns the usergroups/:id display function of the newly created usergroup

Membership-management actions (adduser, removeuser, reorder, description) are allowed for admins, editors, and the group's owner (the `usergroup_owner` parameter). Staff groups (gods, e2gods, Content Editors) are managed by admins only. Each member added or removed is written to the security log ("Usergroup members"), with who did it; leaving isn't.

### /api/usergroups/:id/action/adduser

**POST** — Adds users or usergroups to the group. Body is a JSON **array** of node_ids; ids that aren't users/usergroups or are already members are skipped.

Returns `{ group: [...] }` (enhanced member list with flags, `is_owner`, `is_current`). 403 (no body) if the caller can't manage the group, guests included; 404 for a non-usergroup id.

### /api/usergroups/:id/action/removeuser

**POST** — Removes members. Body is a JSON array of node_ids. The owner can't be removed (`{success: 0, error: "Cannot remove the group owner. Transfer ownership first."}`); transfer ownership first.

Returns `{ group: [...] }`. Same permission responses as adduser.

### /api/usergroups/:id/action/leave

**POST only**

Allows a logged-in user to leave a usergroup they are a member of. Unlike `removeuser`, this endpoint does not require admin permissions - any member can remove themselves from a group.

**Request:** No body required (empty POST)

**Response on success (200):**
```json
{
  "success": true,
  "message": "You have left [usergroup name]"
}
```

**Error responses:**
* **400 Bad Request** - User is not a member of this group
* **200 with error** - The group's owner has to transfer ownership first: `You own this group. Transfer ownership first.`
  ```json
  { "success": false, "error": "You are not a member of this group" }
  ```
* **403 Forbidden** - User is not logged in (guest)
  ```json
  { "success": false, "error": "Must be logged in to leave a group" }
  ```
* **404 Not Found** - Invalid usergroup ID
  ```json
  { "success": false, "error": "Usergroup not found" }
  ```

**Tests:** [t/004_usergroups.t](../t/004_usergroups.t) (Tests 5-8: leave success, not a member, guest forbidden, invalid group)

### /api/usergroups/:id/action/reorder

**POST** - Requires admin, editor, or owner permission

Reorders members within a usergroup. This is useful for changing the leader (first member) or organizing members in a specific order.

**Request:** Array of node IDs in the desired order: every current member, once
```json
[123, 456, 789]
```

**Response on success (200):**
```json
{
  "success": true,
  "group": [/* enhanced member data with flags, is_owner, is_current */]
}
```

**Error responses:**
* **200 with error** - Node ID not in group
  ```json
  { "success": false, "error": "Node 999 is not in this group" }
  ```
* **200 with error** - Somebody joined or left since the list was loaded, so saving it would undo that: `The members have changed since you opened this list. Reload the page and try again.`
* **403 Forbidden** - User doesn't have permission to manage this group

**Tests:** [t/004_usergroups.t](../t/004_usergroups.t) (Tests 9-11)

### /api/usergroups/:id/action/description

**POST only** - Requires admin, editor, or owner permission

Updates the usergroup's description (doctext).

**Request:**
```json
{ "doctext": "New description content" }
```

**Response on success (200):**
```json
{
  "success": true,
  "doctext": "New description content"
}
```

**Error responses:**
* **200 with error** - Missing doctext parameter
  ```json
  { "success": false, "error": "Missing doctext parameter" }
  ```
* **403 Forbidden** - User doesn't have permission

**Tests:** [t/004_usergroups.t](../t/004_usergroups.t) (Tests 15-21)

### /api/usergroups/:id/action/transfer_ownership

**POST only** - Requires owner or admin permission

Transfers ownership of a usergroup to another member. The new owner must already be a member of the group.

**Request:**
```json
{ "new_owner_id": 12345 }
```

**Response on success (200):**
```json
{
  "success": true,
  "message": "Ownership transferred to username",
  "group": [/* enhanced member data */]
}
```

**Error responses:**
* **200 with error** - New owner is not a member
  ```json
  { "success": false, "error": "New owner must be a member of the group" }
  ```
* **200 with error** - Missing new_owner_id
  ```json
  { "success": false, "error": "Missing new_owner_id parameter" }
  ```
* **403 Forbidden** - Only owner can transfer (unless admin)
  ```json
  { "success": false, "error": "Only the owner can transfer ownership" }
  ```

**Tests:** [t/004_usergroups.t](../t/004_usergroups.t) (Tests 22-29)

### /api/usergroups/:id/action/weblogify

**POST** (set) or **DELETE** (remove) - Requires admin permission

Sets the weblog display name for a usergroup, enabling the "post to usergroup" feature. When a usergroup is weblogified, members can post content to the group's weblog from the AdminModal. The display name appears as the button label (e.g., "Edevify" for E2 Development).

Its members are offered it from then on: which groups someone can post to is worked out when it's asked for (`weblog_ids` in `Everything::Node::user`).

**Request:**
```json
{ "ify_display": "Edevify" }
```

**Response on success (200):**
```json
{
  "success": true,
  "message": "Weblog display set to 'Edevify' for E2 Development",
  "ify_display": "Edevify"
}
```

**Error responses:**
* **200 with error** - Missing ify_display parameter
  ```json
  { "success": false, "error": "Missing ify_display parameter" }
  ```
* **403 Forbidden** - Only admins can modify weblog settings
  ```json
  { "success": false, "error": "Only admins can modify weblog settings" }
  ```
* **404 Not Found** - Usergroup not found
  ```json
  { "success": false, "error": "Usergroup not found" }
  ```

A `DELETE` to the same path removes the weblog setting, returning `{success: 1, message}`.

**Tests:** [t/004_usergroups.t](../t/004_usergroups.t) (Tests 30-35)

### GET /api/usergroups/:id/writeups

Returns the Usergroup Writeups nodelet payload for the given group, `{success: 1, usergroupData}`, so the nodelet can repaint after the user picks a different group (the choice itself is saved via the `nodeletusergroup` preference). Logged-in users only (401 for guests); 404 with `{success: 0, error: "Usergroup not found"}` for a bad id.

## Writeups

**Test Coverage: ✅** ([t/056_writeups_api.t](../t/056_writeups_api.t))

### /api/writeups

Always returns UNIMPLEMENTED

### /api/writeups/:id

Returns all of the items in /api/nodes/:id, plus the following:

* **doctext** - Writeup text
* **cools** - Array of node references of users that have C!ed the writeup
* **softlinks** - The softlinks of the parent node for display purposes
* **writeuptype** - The text representation of the type of writeup, such as "thing","person","place","definition"
* **parent** - Node reference to the parent e2node if it exists. The lack of this field denotes an error that should be handled

If a user has voted on it:
* **vote** - Which way the user voted

If a user has voted on it or is the author:
* **reputation** - The reputation of the node if you have voted on it or if it is yours
* **upvotes** - The number of people who have voted up on a node
* **downvotes** - The number of people who have voted down on a node

If a user owns it
* **notnew** - Whether the node was hidden from New Writeups

### /api/writeups/create

Not available (`CREATE_ALLOWED` is off, so the inherited create returns 405). Writeups are made only by publishing a draft: `POST /api/drafts/:id/publish` (#4802 retired the old direct-create path).

### /api/writeups/:id/action/update

The in-place writeup edit (`InlineWriteupEditor`): the writeup's author or an editor; see the field notes under `/api/nodes/:id/action/update`. Test: [t/262_node_updates.t](../t/262_node_updates.t).

A published writeup always has text. Test: [t/311_blanked_writeups.t](../t/311_blanked_writeups.t) (#4939).

* A `doctext` with nothing visible in it (empty, only spaces, only tags) moves the writeup back to its author's drafts, keeping the text it had: `{ "success": 1, "unpublished": 1, "node_id": 123, "message": "..." }`. An editor doing that to someone else's insured writeup gets `{ "success": 0, "error": "writeup_insured", "message": "..." }`.
* Cutting one from 20 or more visible characters to fewer sends the "a writeup is blanked" notification to the editors who follow it.

## E2nodes

**Test Coverage: ✅** ([t/061_e2nodes_api.t](../t/061_e2nodes_api.t))

### /api/e2nodes

Always returns UNIMPLEMENTED

### /api/e2nodes/:id

Returns all of the items in /api/nodes/:id, plus the following:

* **group** - If there are writeups in the node, a listing of /api/writeups objects
* **softlinks** - An array of node references with an additional parameter: ``hits``. They are in hits order
* **createdby** - Node reference to the user that created the e2node. Internally, all e2nodes are owned by "Content Editors" so they cannot be retitled or deleted by random users.

### /api/e2nodes/create

Accepts a POST parameter with the following parameters:

* **title** - The title of the e2node to create

Note that due to a quirk in the security model of e2, all e2node owners are set to "Content Editors" in the system, with an additional owner set in a different table.

Returns the display of e2nodes/:id of the newly created object

### POST /api/e2nodes/bulk-rename

**Editors only.** Body: `{ "renames": [ { "from": "old title", "to": "new title" }, ... ] }`. Returns `{success: 1, results: [{from, to, typed, status, message?}, ...], counts: {status: n}}` (`typed` is the new title as sent) with a per-row status of `renamed`, `not_found`, `no_change`, `target_exists`, or `error` (a title over 240 characters). New titles are tidied as on every other form. Non-editors get `{success: 0, error: "Permission denied"}`.

Editor tools for a single e2node (firmlinks, lock, title, writeup order, softlinks) live under `/api/e2node/:id/...` — see **E2node Editor Tools** below.

## Drafts

**Test Coverage: ✅** ([t/065_drafts_api.t](../t/065_drafts_api.t))

Current version: *1 (beta)*

Manages user drafts for the E2 Editor Beta. Drafts are nodes of type "draft" that allow users to compose and revise content before publishing. Supports CRUD operations, pagination, and publication status management.

All draft methods require logged-in users and return 401 Unauthorized for Guest User. Most draft errors still use 4xx/5xx statuses with a `{success: 0, error}` body (noted per endpoint); `DELETE` follows the 200 convention.

Routes: `GET|POST /api/drafts`, `GET /api/drafts/search`, `GET|PUT|POST|DELETE /api/drafts/:id`, `POST /api/drafts/:id/parent`, `GET /api/drafts/publishas_options`, `POST /api/drafts/:id/publish`, `POST /api/drafts/:id/republish`, `POST /api/drafts/:id/mark_reviewed`, `POST /api/drafts/preview`. An unsupported method on `/api/drafts` or `/api/drafts/:id` is refused with `method_not_allowed`.

### GET /api/drafts

Returns a paginated list of the current user's drafts, ordered by most recently modified first.

**Query Parameters:**
* **limit** - Number of drafts to return (optional, default: 20; values outside 1–100 fall back to 20)
* **offset** - Number of drafts to skip for pagination (optional, default: 0)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "drafts": [
    {
      "node_id": 2213271,
      "title": "Test draft to create",
      "createtime": "2025-12-01 06:46:52",
      "status": "private",
      "doctext": "<p>Draft content</p>"
    }
  ],
  "pagination": {
    "limit": 20,
    "offset": 0,
    "total": 12,
    "has_more": false
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **drafts** - Array of draft summary objects
* **pagination** - Pagination metadata object:
  * **limit** - Number of items requested
  * **offset** - Starting position in results
  * **total** - Total number of drafts user has
  * **has_more** - Boolean indicating if more drafts are available
* **prefer_raw_html** - 1 if the member writes in raw HTML rather than the visual editor, else 0

**Draft Object Keys:**
* **node_id** - Draft's unique identifier
* **title** - Draft title
* **createtime** - When the draft was created (MySQL datetime format)
* **status** - Human-readable publication status (private, shared, findable, review, removed, …), or `unknown`
* **doctext** - Full draft content
* **collaborators** - Who may edit the draft: names between commas, or `""`

**Example Request:**

```bash
curl https://everything2.com/api/drafts?limit=20&offset=0 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Drafts are ordered by `createtime DESC` (newest first)
- An out-of-range limit falls back to 20 (not clamped)
- A negative offset falls back to 0
- Total count query runs separately for accurate pagination metadata

### GET /api/drafts/:id

Retrieves the full content and metadata for a specific draft.

**URL Parameters:**
* **id** - The node_id of the draft (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "draft": {
    "node_id": 2213271,
    "title": "Test draft to create",
    "doctext": "<p>Draft content here</p>",
    "status": "private",
    "createtime": "2025-12-01 06:46:52",
    "collaborators": "normaluser8, edev"
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **draft** - Draft object with:
  * **node_id** - Draft's unique identifier
  * **title** - Draft title
  * **doctext** - Full HTML content of the draft
  * **status** - Human-readable publication status
  * **createtime** - Creation timestamp
  * **collaborators** - Names between commas (author only; absent for anyone else)

**Error Responses:**

* **400 Bad Request** - Invalid draft ID
* **403 Forbidden** - Caller is neither the author nor allowed to see the draft under its publication status (the same visibility rule the draft page uses)
* **404 Not Found** - Draft doesn't exist

**Example Request:**

```bash
curl https://everything2.com/api/drafts/2213271 \
  -H "Cookie: userpass=..."
```

### POST /api/drafts

Creates a new draft with the specified title and optional initial content.

**Request Body (JSON):**
* **title** - Draft title (optional, defaults to "Untitled Draft"; without brackets, bars or repeated spaces)
* **doctext** - Initial draft content (optional, defaults to empty string)
* **parent_e2node** - The node ID of an e2node to attach the draft to (optional). Its page lists attached drafts to whoever may read them (`contentData.attached_drafts`: `[{node_id, title, status, author}]`)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "draft": {
    "node_id": 2213272,
    "title": "My New Draft",
    "status": "private"
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **draft** - Newly created draft object with node_id, title, and status

**Validation:**
* Title is tidied - defaults to "untitled draft" if empty
* Duplicate titles are handled by appending " (N)" where N increments
* All new drafts default to "private" publication status
* Draft type and default status are looked up from the database (not hardcoded)

**Error Responses:**

* **400 Bad Request** - Invalid JSON in request body
* **401 Unauthorized** - User is not logged in
* **500 Internal Server Error** - Failed to create draft node

**Example Request:**

```bash
curl -X POST https://everything2.com/api/drafts \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"title": "My Draft", "doctext": "<p>Initial content</p>"}'
```

**Implementation Notes:**

- Uses `insertNode()` to create the draft node with proper type and ownership
- Document content is stored in the `document` table (joined on `document_id`)
- Publication status is stored in the `draft` table
- Title uniqueness check prevents conflicts for the same user

### PUT /api/drafts/:id

Updates an existing draft's content, title, publication status, or collaborators.

**Who:** the author, or a collaborator the draft lets edit it (`$draft->can_edit($user)`: a user named in the draft's `collaborators`, a member of a usergroup named there, or anyone logged in if it says `everybody`, on a shared, public or findable draft). A collaborator may change `doctext` and `title`; `status` and `collaborators` are the author's only (#4760, #4773).

**URL Parameters:**
* **id** - The node_id of the draft to update (required)

**Request Body (JSON):**

At least one of the following fields must be provided:
* **title** - New title (optional, will be cleaned and checked for uniqueness among the author's drafts)
* **doctext** - New content (optional, current version is stashed before update)
* **status** - New publication status (optional): `private`, `shared`, `findable`, `public` or `review`, or the one the draft already has
* **collaborators** - Who may edit the draft (optional, author only): user and usergroup names, or `everybody`, between commas. Names are stored with their canonical spelling, duplicates dropped; `""` clears the list. An unknown name, Guest User, or a list longer than 255 characters refuses the whole request (`invalid_collaborators`) and nothing is saved

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "updated": {
    "title": "Updated Title",
    "doctext": 1,
    "status": "findable"
  },
  "draft_id": 2213271,
  "doctext": "<p>The current content...</p>"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **updated** - Object showing which fields were updated
* **draft_id** - The ID of the updated draft
* **doctext** - The current doctext content from the database (source of truth for keeping client state in sync)

**Version History:**

When updating `doctext`, the current content is automatically saved to version history before being overwritten:
- Saved to the `autosave` table with `save_type = 'manual'`, filed under the draft's author whoever saves, so the author's history includes text a collaborator replaced
- Only saved if current content differs from new content
- Old versions are automatically pruned (keeps last 20)

**Status Change Notifications:**

When changing status to "review", a node note is automatically created:
- Note text: "author requested review"
- `noter_user` set to 0 (system note)
- Timestamp set to NOW()

`POST` to the same path is accepted as an alias for `PUT`. If the draft has already been published, the response is `{success: 1, already_published: 1, writeup_id, message}` (so late autosaves don't error).

**Error Responses:**

* **400 Bad Request** - Invalid draft ID or JSON, or node is not a draft (`not_a_draft`)
* **403 Forbidden** - User is neither the author nor a collaborator who may edit it (`permission_denied`)
* **200 `{success: 0, error: 'permission_denied'}`** - A collaborator tried to change `status` or `collaborators`; nothing is saved
* **200 `{success: 0, error: 'invalid_collaborators', message}`** - The collaborator list names someone unknown, Guest User, or is too long; nothing is saved
* **200 `{success: 0, error: 'invalid_status', message}`** - The status isn't one an author can choose; nothing is saved
* **404 Not Found** - Draft doesn't exist

**Example Request:**

```bash
curl -X PUT https://everything2.com/api/drafts/2213271 \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"title": "Updated Title", "status": "findable"}'
```

**Implementation Notes:**

- Title updates check for duplicates and auto-append " (N)" if needed
- Content updates trigger version history stashing
- Multiple fields can be updated in a single request
- All changed fields are saved with one `updateNode()` (bumping the draft's cache version), skipping the draft's `on_save`

### DELETE /api/drafts/:id

Permanently deletes a draft. This action cannot be undone.

**URL Parameters:**
* **id** - The node_id of the draft to delete (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Draft deleted successfully"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **message** - Human-readable confirmation message

**Error Responses (all HTTP 200 with `success: 0`):**

* `"Must be logged in to delete drafts"`
* `"Draft not found"` / `"Node is not a draft"`
* `"You can only delete your own drafts"` (author or admin only)
* `"Failed to delete draft"`

**Example Request:**

```bash
curl -X DELETE https://everything2.com/api/drafts/2213271 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Authors can delete their own drafts; admins can delete any draft
- Deletion removes the node and associated data (document content, autosave history, node notes, links)
- Uses `nukeNode()` for complete removal

### GET /api/drafts/search

Searches the current user's drafts by title and content.

**Query Parameters:**
* **q** - Search query string (required, minimum 2 characters)
* **limit** - Maximum number of results to return (optional, default: 20, max: 50)
* **other_user** - Optional username; searches that user's drafts that are visible to the caller instead of your own

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "drafts": [
    {
      "node_id": 2213271,
      "title": "My Draft About Cats",
      "createtime": "2025-12-01 06:46:52",
      "status": "private",
      "doctext": "<p>Content mentioning cats...</p>"
    }
  ],
  "query": "cats"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **drafts** - Array of matching draft objects (may be empty)
* **query** - The search query that was executed
* **message** - Only present when query is too short

**Draft Object Keys:**
* **node_id** - Draft's unique identifier
* **title** - Draft title
* **createtime** - When the draft was created (MySQL datetime format)
* **status** - Human-readable publication status
* **doctext** - Full HTML content of the draft

**Error Responses:**

* **401 Unauthorized** - User is not logged in

**Query Too Short Response:**

When the query is less than 2 characters:

```json
{
  "success": 1,
  "drafts": [],
  "message": "Search query too short (minimum 2 characters)"
}
```

**Example Requests:**

```bash
# Search for drafts containing "poetry"
curl "https://everything2.com/api/drafts/search?q=poetry" \
  -H "Cookie: userpass=..."

# Search with custom limit
curl "https://everything2.com/api/drafts/search?q=cats&limit=10" \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Searches both title and doctext fields using SQL LIKE
- Case-insensitive matching
- Special characters (%, _, \) are escaped to prevent SQL injection
- Results ordered by createtime descending (newest first)
- Returns full doctext content for each match (client can truncate for display)
- Uses the existing `authortype` composite index for efficient filtering by user

### POST /api/drafts/:id/publish

Publishes a draft as a writeup, converting it from a draft node to a writeup node.

**URL Parameters:**
* **:id** - Draft node ID (required)

**Request Body (JSON):**
* **parent_e2node** - The e2node ID to publish under (required)
* **wrtype_writeuptype** - The writeuptype node ID (required)
* **feedback_policy_id** - Feedback policy ID (optional, default: 0)
* **notnew** - Set to 1 to hide from New Writeups (optional, default: 0)
* **publish_as** - Optional system account to publish as (one of the titles from `GET /api/drafts/publishas_options`); 403 `cannot_publish_as` if not allowed

It goes after the e2node's other writeups, except that a lede goes first and Webster 1913's entry stays last (test: [t/497_publishing.t](../t/497_publishing.t)). The writeup's `publishtime` is always the moment it's published (test: [t/265_publish_time.t](../t/265_publish_time.t)). A draft that was a writeup before keeps its votes and C!s.

The author gains 5 XP. Nobody does when it's published as another account, or in a maintenance e2node (`maintenance_nodes` in Configuration.pm), where it's also always hidden from New Writeups. Test: [t/308_publish_rules.t](../t/308_publish_rules.t).

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "writeup_id": 2213271,
  "e2node_id": 123456,
  "message": "Draft published successfully"
}
```

**Idempotent Response:**

If the draft was already published (e.g., retry after network failure), returns:

```json
{
  "success": 1,
  "already_published": 1,
  "writeup_id": 2213271,
  "e2node_id": 123456,
  "message": "Draft was already published"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **writeup_id** - The writeup node ID (same as the original draft ID)
* **e2node_id** - The parent e2node ID
* **already_published** - Present and true if draft was previously published
* **message** - Human-readable status message

**Error Responses:**

* **400 Bad Request** - Invalid or missing parameters
  ```json
  { "success": 0, "error": "invalid_id" }
  { "success": 0, "error": "not_a_draft" }
  { "success": 0, "error": "missing_parent", "message": "parent_e2node is required" }
  { "success": 0, "error": "invalid_parent", "message": "Invalid e2node ID" }
  { "success": 0, "error": "missing_writeuptype", "message": "wrtype_writeuptype is required" }
  { "success": 0, "error": "invalid_writeuptype", "message": "Invalid writeuptype ID" }
  ```

* **200 with `success: 0`** - The publisher is on Node Forbiddance or suspended from writeups (`publish_not_allowed`; test: [t/264_publish_checks.t](../t/264_publish_checks.t)), the writeup type is editor-only (`writeuptype_not_allowed`), the target e2node is locked against new writeups (`node_locked`), the draft has no text (`empty_draft`), or its author already has a writeup in the e2node (`already_have_writeup`, with that one's `writeup_id`). Each has a `message` to show the member

* **403 Forbidden** - User doesn't own the draft (`permission_denied`), or `publish_as` isn't permitted (`cannot_publish_as`)
  ```json
  { "success": 0, "error": "permission_denied" }
  ```

* **404 Not Found** - Draft doesn't exist
  ```json
  { "success": 0, "error": "not_found" }
  ```

* **409 Conflict** - E2node is locked by another operation
  ```json
  { "success": 0, "error": "node_locked", "message": "E2node is locked by another operation. Please try again." }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/drafts/2213271/publish \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{
    "parent_e2node": 123456,
    "wrtype_writeuptype": 789,
    "notnew": 0
  }'
```

**Implementation Notes:**

- Uses row-level locking on the e2node to prevent race conditions
- All or nothing: if a step fails the draft is left as it was, and the reply is 200 with `publish_failed`
- Converts the draft node type to writeup type
- Creates entries in: writeup, nodegroup, newwriteup tables (not `publish`: that table is the insurance ledger, written only by insure)
- Updates draft table to mark as published (publication_status = 0)
- Idempotent: safe to retry if the first request succeeded but client didn't receive response
- Client should implement retry logic with exponential backoff for transient failures

### POST /api/drafts/:id/parent

Attaches the draft to an e2node (author only), in place of any it was attached to; publishing it detaches it. Body: `{ "e2node_id": 123 }` or `{ "e2node_title": "Title" }`; a title that doesn't exist yet creates the e2node. With `publish_as` (an account from `GET /api/drafts/publishas_options`) a new e2node is created by that account; one the member may not use is refused with 200 `{success: 0, error: "cannot_publish_as", message}`. Returns `{success: 1, e2node: {node_id, title, created}, message}`. Errors (4xx with `{success: 0, error}`): `invalid_id`, `invalid_json`, `not_found`, `permission_denied`, `invalid_e2node`, `invalid_title`, `missing_e2node`, `create_failed`.

### GET /api/drafts/publishas_options

Lists the system accounts the current user may publish a writeup as: `{success: 1, options: [{title, node_id}, ...]}` (empty for most users).

### POST /api/drafts/:id/republish

**Editors and admins only.** Republishes a draft whose publication status is `removed` back as a writeup (original createtime becomes the publishtime; hidden from New Writeups; it keeps the votes and C!s it had). Body: `{ "e2node_title": "...", "e2node_id": 123 (optional), "wrtype_writeuptype": 456 }`; a missing e2node is created. Returns `{success: 1, writeup_id, e2node_id, message}`. Errors are 4xx with `{success: 0, error}` (403 for non-editors; 400 if the draft isn't `removed` or parameters are missing; 409 `node_locked`), except 200 with `success: 0` for an e2node that's locked against new writeups (`node_locked`) or a step that failed (`publish_failed`, with nothing changed).

### POST /api/drafts/:id/mark_reviewed

**Editors only.** For a draft in `review` status: sets it back to `private` and adds a system node note ("Marked reviewed by …"), which removes it from the For Review queue. Returns `{success: 1, draft_id, status: "private", message}`. Errors: 403 `permission_denied`, 404 `not_found`, 400 `not_in_review`.

### POST /api/drafts/preview

Renders E2 link syntax for the editor preview. Body: `{ "html": "..." }`. Returns `{success: 1, html}` with `[links]` converted. Logged-in users only.

## Autosave

**Test Coverage: ✅** ([t/074_autosave_api.t](../t/074_autosave_api.t))

Current version: *1 (beta)*

Handles automatic and manual saving of editor content with version history. The autosave system stores previous versions in the `autosave` table, keeping the last 20 versions per user+node combination. Used by the E2 Editor Beta for both autosave functionality and version history.

All autosave methods require logged-in users (401 for guests). Autosave is for the draft editor: saving and restoring work only on **your own drafts**, history shows only your own versions, and deleting an entry requires being its author (or an admin). Errors use 4xx/5xx statuses with a `{success: 0, error, message}` body. `GET`/`DELETE` are the only methods accepted on `/api/autosave/:id` (others return 405 `method_not_allowed`).

### POST /api/autosave

Saves content for a node, automatically stashing the previous version to history.

**Request Body (JSON):**
* **node_id** - The node to save (required, must be positive integer)
* **doctext** - Content to save (required, can be empty string)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "saved": 1,
  "autosave_id": 123,
  "save_type": "auto"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **saved** - Boolean (1/0) indicating whether content was actually saved (0 with `message: "no_changes"` if the content is unchanged)
* **autosave_id** - ID of the autosave history entry (only present if previous content was stashed)
* **save_type** - Always "auto" for this endpoint
* **already_published** - Present and true if the draft was already published as a writeup

**Idempotent Response:**

If the draft was already published (e.g., autosave fired after publish completed), returns:

```json
{
  "success": 1,
  "already_published": 1,
  "saved": 0,
  "message": "Draft was already published as a writeup"
}
```

**Behavior:**

1. **Permission Check**: The node must be a draft authored by the caller
2. **Change Detection**: Compares new content with current content in `document` table
3. **No-Op If Unchanged**: Returns `success: 1, saved: 0, message: "no_changes"` if content matches
4. **Stash Previous Version**: If content differs, saves current content to `autosave` table before updating
5. **Update Document**: Writes new content to `document` table
6. **Prune Old Versions**: Keeps only the last 20 autosave entries per user+node

**Error Responses:**

* **400 Bad Request** - Invalid JSON (`invalid_json`) or missing/invalid node_id
  ```json
  { "success": 0, "error": "invalid_node_id", "message": "..." }
  ```

* **403 Forbidden** - Node isn't one of the caller's own drafts
  ```json
  { "success": 0, "error": "permission_denied", "message": "..." }
  ```

* **404 Not Found** - Node doesn't exist
  ```json
  { "success": 0, "error": "node_not_found", "message": "..." }
  ```

* **500 Internal Server Error** - Database operation failed
  ```json
  { "success": 0, "error": "stash_failed", "message": "..." }
  { "success": 0, "error": "update_failed", "message": "..." }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/autosave \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"node_id": 2213271, "doctext": "<p>Updated content</p>"}'
```

**Implementation Notes:**

- Used by E2 Editor Beta for autosave every 60 seconds
- Prevents unnecessary database writes by detecting unchanged content
- Version history is created BEFORE updating to preserve the previous state
- Autosave pruning runs after every save to maintain 20-version limit
- All autosaves are marked with `save_type = 'auto'` to distinguish from manual saves

### GET /api/autosave/:node_id

Retrieves all autosaved versions for a specific node, including full content.

**URL Parameters:**
* **node_id** - The node ID to get autosaves for (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "node_id": 2213271,
  "autosaves": [
    {
      "autosave_id": 456,
      "doctext": "<p>Version 3 content</p>",
      "createtime": "2025-12-01 14:30:00",
      "save_type": "auto"
    },
    {
      "autosave_id": 455,
      "doctext": "<p>Version 2 content</p>",
      "createtime": "2025-12-01 14:29:00",
      "save_type": "manual"
    }
  ]
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **node_id** - The requested node ID
* **autosaves** - Array of autosave objects (max 20, most recent first)

**Autosave Object Keys:**
* **autosave_id** - Unique identifier for this version
* **doctext** - Full HTML content of this version
* **createtime** - When this version was saved (MySQL datetime)
* **save_type** - "auto" (autosave) or "manual" (explicit save/restore)

**Example Request:**

```bash
curl https://everything2.com/api/autosave/2213271 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Only returns autosaves created by the current user for the specified node
- Results are ordered by `createtime DESC` (most recent first)
- Limit is enforced by `max_autosaves_per_node` (default: 20)
- Includes full `doctext` for restoration purposes

### GET /api/autosave/:node_id/history

Retrieves version history metadata without full content (optimized for list views).

**URL Parameters:**
* **node_id** - The node ID to get history for (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "node_id": 2213271,
  "versions": [
    {
      "autosave_id": 456,
      "createtime": "2025-12-01 14:30:00",
      "save_type": "auto",
      "content_length": 1234,
      "preview": "<p>Version 3 content</p>..."
    }
  ]
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **node_id** - The requested node ID
* **versions** - Array of version metadata objects (max 20, most recent first)

**Version Object Keys:**
* **autosave_id** - Unique identifier for this version
* **createtime** - When this version was saved
* **save_type** - "auto" or "manual"
* **content_length** - Size of the doctext in bytes
* **preview** - First 100 characters of the doctext

**Error Responses:**

* **400 Bad Request** - Invalid node_id
* **403 Forbidden** - User doesn't own the draft
  ```json
  { "success": 0, "error": "permission_denied",
    "message": "You can only view history for your own drafts" }
  ```

**Example Request:**

```bash
curl https://everything2.com/api/autosave/2213271/history \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Optimized for version history UI - doesn't fetch full content
- Uses `LENGTH(doctext)` and `LEFT(doctext, 100)` in SQL for efficiency
- Verifies ownership before returning history
- Used by E2 Editor Beta's "Version History" modal

### POST /api/autosave/:autosave_id/restore

Restores a previous version from history to the main document.

**URL Parameters:**
* **autosave_id** - The autosave entry ID to restore (required)

**Request Body:**

None required - empty POST request.

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "restored_from": 456,
  "node_id": 2213271,
  "doctext": "<p>The restored text</p>"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **restored_from** - The autosave_id that was restored
* **node_id** - The node that was updated
* **doctext** - The text now in the draft

**Behavior:**

1. **Fetch Version**: Retrieves the autosave entry with full content
2. **Verify Ownership**: Ensures user owns the autosave, and that the target node is still a draft the user owns
3. **Stash Current**: Saves current document content to autosave with `save_type = 'manual'` before restoring
4. **Restore Content**: Updates document table with the restored content
5. **Prune History**: Keeps only last 20 versions after stash

**Error Responses:**

* **400 Bad Request** - Invalid autosave_id
* **403 Forbidden** - User doesn't own the version, or the node is no longer their draft
* **404 Not Found** - Version doesn't exist
* **405** - Used a method other than POST (`method_not_allowed`)

**Example Request:**

```bash
curl -X POST https://everything2.com/api/autosave/456/restore \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Current content is ALWAYS stashed before restoring (unless identical)
- Stashed content is marked `save_type = 'manual'` to indicate explicit user action
- After restore, the document table contains the restored version
- The restored version remains in autosave history
- Version history pruning maintains 20-version limit

### DELETE /api/autosave/:autosave_id

Deletes a specific autosave entry from version history.

**URL Parameters:**
* **autosave_id** - The autosave entry ID to delete (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "deleted": 456
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **deleted** - The autosave_id that was deleted

**Error Responses:**

* **400 Bad Request** - Invalid autosave_id
* **403 Forbidden** - User doesn't own the autosave (unless admin)
* **404 Not Found** - Autosave entry doesn't exist

**Example Request:**

```bash
curl -X DELETE https://everything2.com/api/autosave/456 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Only the autosave author can delete their own entries
- Admins can delete any autosave entry
- Deletion is permanent and cannot be undone
- Does not affect the main document content
- Useful for pruning unwanted versions from history

## Documents

### PUT /api/documents/:id

Updates the `doctext` of a document-family node. Body: `{ "doctext": "..." }`. Logged-in users only (401 for guests). For `document`, `edevdoc` and `oppressor_document` nodes; anything else is `Document not found` (drafts, writeups and the like have endpoints of their own). Editors may edit any of them; authors may edit their own, except an `oppressor_document`. Returns `{success: 1, document: {node_id, title, doctext}}`; errors are 200 with `{success: 0, error}` (`Document not found`, `Permission denied`, `Missing doctext`).

Related single-type editors (all logged-in, gated by the node's update permission; guests get 401, other errors are 200 `{success: 0, error}`):

* **POST /api/e2clients/:id** — update an e2client: any of `title` (≤240), `version`, `homeurl`, `dlurl`, `clientstr` (≤255 each), `doctext`. `homeurl`/`dlurl` must be `http(s)://` addresses (`{success: 0, error}` otherwise).
* **POST /api/podcasts/:id** — update a podcast: `title` (≤240), `link` (an `http(s)://` address), `description`, `pubdate` (a real date, `YYYY-MM-DD` with an optional time).
* **POST /api/recordings** — create a recording: `{ title (≤64), appears_in: <podcast id> }`; requires edit permission on the podcast.
* **POST /api/recordings/:id** — update a recording: `title`, `link` (an `http(s)://` address), `read_by_name`, or `writeup_author` + `writeup_title` (resolves the writeup; send both, or both empty to clear it).

## Messages

**Test Coverage: ✅ 100%** (6/6 endpoints tested - t/032_messages_api.t)

Current version: *1 (beta)*

Retrieves, sends, and sets status on messages. Supports viewing bot inboxes (Cool Man Eddie, Klaproth, etc.) for authorized users and filtering by usergroup.

### /api/messages

Returns the top 15 messages ordered by newest first.

Takes the following optional GET parameters:
* **limit** - Number of messages to return at a time. If left blank defaults to 15. Maximum of 100
* **offset** - Offset of the number of messages to return from DESC sorting
* **for_user** - Node ID of user whose inbox to view. Used for viewing bot inboxes. Requires authorization (user must have access to that bot's inbox via the `bot inboxes` setting - see Bot Inbox Access below). With `outbox=1`, shows that bot's sent messages
* **for_usergroup** - Node ID of usergroup to filter by. Only returns messages sent to the specified usergroup. Must be 0 or a valid usergroup ID
* **from_user** - (inbox) Only messages from this user id
* **to_user** - (outbox) Only messages sent to this user id
* **archive** - Set to 1 to retrieve archived messages instead of active messages (default: 0)
* **outbox** - Set to 1 for sent messages instead of the inbox (default: 0)

Messages have the following keys:

* **message_id** - The internal message identifier
* **timestamp** - The creation time of the message in ISO format
* **for_user** - The node reference of the receiving user. This is the logged in user, or when viewing a bot inbox, the bot user
* **author_user** - The node reference of the sending user
* **msgtext** - The text of the message
* **for_usergroup** - The node reference of the group the message was sent to. Missing if not a usergroup message

Users who are not logged in should expect to receive 401 Unauthorized

#### Bot Inbox Access

Authorized users can view the inboxes of system bots (Cool Man Eddie, Klaproth, EDB, etc.) using the `for_user` parameter. Authorization is controlled by the `bot inboxes` setting node, which maps bot usernames to required usergroups:

```
Cool Man Eddie → Content Editors
Klaproth → Content Editors
EDB → Content Editors
Content_Salvage → CST_Group
Virgil → e2docs
```

Admins have access to all bot inboxes. Other users need to be editors **and** members of the usergroup mapped to that bot.

**Example - View Cool Man Eddie's inbox:**
```bash
curl https://everything2.com/api/messages?for_user=51&limit=25 \
  -H "Cookie: userpass=..."
```

**Error Responses:**
* **403 Forbidden** - User doesn't have access to the requested bot inbox (`{"error": "Cannot access this inbox"}`)
* **400 Bad Request** - `for_user` isn't a valid user

### /api/messages/mailbox

What the Message Inbox and Message Outbox pages open with: `{success: 1, messages, inbox_count, archived_count, outbox_count, page_size, bots, usergroups}`. `messages` is the first page of the caller's own inbox, or of what they sent with `outbox=1`. `bots` are the bot inboxes they may open (editors only), and `usergroups` the ones worth filtering by: those they have mail from, and those they're in.

### /api/messages/:id

Returns the message at :id, formatted per the */api/messages* construct. Users who do not own the message should expect to receive 403 Forbidden.

### /api/messages/:id/action/delete

Deletes the message at :id. 

Returns 403 Forbidden if you don't own the message or the message does not exist.

On success returns a hash with the id of the deleted message.

### /api/messages/:id/action/archive

Archives the message at :id

Return parameters the same as action/delete

### /api/messages/:id/action/unarchive

Unarchives the message at :id

Return parameters the same as action/delete

### /api/messages/:id/action/delete_outbox

Deletes one of your own sent (outbox) messages, or one sent by a bot whose inbox you may open. Returns `{"id": <message_id>}`; 403 if it's neither.

### /api/messages/create

Sends a message. Supports sending messages to users, usergroups, and sending as a bot (for authorized users).

Accepts a JSON POST with the following parameters:
* **for** - The name of the user or usergroup to have the message delivered to. Underscores count as spaces (as in the chatterbox's `/msg`)
* **for_id** - More precise and preferred version of the user to be sent. Takes precedence over **for** if both are provided
* **message** - The message text to send. The message forms stop at 512 characters; over 1000 is refused. Line breaks are kept (clients display them); Windows line endings, trailing spaces, runs of more than one blank line and leading/trailing whitespace are tidied before sending
* **send_as** - (Optional) Node ID of a bot user to send the message as. Requires authorization (user must have access to that bot's inbox via the `bot inboxes` setting). If not provided, message is sent as the current user

**Send-as-Bot Feature:**

Authorized users (editors, admins, etc.) can send messages as system bots using the `send_as` parameter. This is useful for bot operators who need to respond to messages received in bot inboxes.

**Example - Send message as Cool Man Eddie:**
```bash
curl -X POST https://everything2.com/api/messages/create \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"for": "someuser", "message": "Hello from CME!", "send_as": 51}'
```

**Responses** (always HTTP 200; check `success`):

* **Sent**:
  ```json
  {"success": 1, "successes": 3, "ignored_by": 0}
  ```
  `ignored_by` counts usergroup members who are ignoring the sender; the message still reached everyone else. Clients show "Message sent, but N members are ignoring you". Sending to a usergroup also sets `poll_messages: 1` (the sender receives their own copy, so the client should refresh). A copy of the sent message goes to the sender's outbox.

* **Not sent**: `{"success": 0, "error": "..."}`, with nothing written to the recipient's inbox or the sender's outbox. The error says why: an empty message, no recipient given, no user or usergroup by that name, a recipient that isn't a user or usergroup, a usergroup you aren't a member of, not authorized to send as that bot, or `"<name> is ignoring you"` (which also sets `ignores: 1`).

React callers use `react/utils/sendMessage.js`, which turns these into a thrown `Error` or a `warning`.

### /api/messages/count

Returns the count of messages in the user's inbox or outbox. Useful for pagination and showing unread counts.

Takes the following optional GET parameters:
* **for_user** - Node ID of user whose inbox to count. Used for viewing bot inbox counts. Requires authorization (see Bot Inbox Access above)
* **for_usergroup** - Node ID of usergroup to filter by. Only counts messages sent to the specified usergroup
* **from_user** / **to_user** - Same sender/recipient filters as `/api/messages`
* **archive** - Set to 1 to count archived messages instead of active messages (default: 0)
* **outbox** - Set to 1 to count sent messages (default: 0)

**Returns:**

200 OK with JSON object containing:

```json
{
  "count": 42,
  "box": "inbox",
  "archive": 0
}
```

**Response Keys:**
* **count** - Number of messages matching the criteria
* **box** - The box type counted ("inbox" or "outbox")
* **archive** - Whether archived messages were counted (0 or 1)

## Message Ignores

**Test Coverage: ✅** ([t/059_messageignores_api.t](../t/059_messageignores_api.t), [t/297_messageignores_by_name.t](../t/297_messageignores_by_name.t) through the real route)

Current version: *1 (beta)*

Sets message blocking preferences. If you block a user, you won't see messages from that user. If you block a usergroup, you won't see messages sent to that usergroup (that presumably you are a member of). Has no other practical effect in blocking non user or usergroup nodes from messaging you.

All methods return 401 Unauthorized for Guest

### /api/messageignores

Lists all of the nodes you are ignoring messages from in an array of nodes in standard node reference JSON format.

### GET /api/messageignores/lists

Both sides of a member's ignore list: `{success: 1, for_user, ignoring_messages_from: [...], messages_ignored_by: [...], state}`. Your own, or for admins and chanops the one of `?username=`; if there's no such user, `state` is `no_such_user` and the lists are your own. Others' `username` is ignored. Unlike the rest, a guest gets HTTP 200 with `success: 0`.

### /api/messageignores/create

Accepts a post with one of two parameters
* **ignore_id** - The node_id to ignore messages from
* **ignore** - The node to ignore messages from. Tries a usergroup first, then a user. If neither are found returns 400 Bad Request  

Returns the ignored node's reference. Ignoring a node you already ignore (by id or by name) is a no-op that returns it again (#4665).

### /api/messageignores/:id

Retrives a node format if you are blocking messages from that node, 404 NOT FOUND otherwise

### /api/messageignores/:id/action/delete

Stops ignoring a particular node at :id

See also **User Interactions** (`/api/userinteractions`), the unified block list that covers both message blocking and hiding a user's writeups.

## Preferences

**Test Coverage: ✅** (t/029_preferences_api.t, t/058_notification_preferences_isolation.t)

Current version: *1 (beta)*

Manages user interface preferences and settings. Preferences control various display and behavior options for the user interface, such as which nodelets to hide, how many new writeups to display, and UI element collapse states.

The `set`, `notifications` and `admin` endpoints return 401 Unauthorized for Guest User. `get` is not guest-gated (a guest simply sees the defaults).

### /api/preferences/get

Returns the current user's preferences as a JSON object containing all allowed preference keys and their values. If a preference has not been explicitly set by the user, the default value is returned.

Returns a flat JSON object with every allowed key (excerpt):

```json
{
  "vit_hidemaintenance": 0,
  "vit_hidenodeinfo": 0,
  "vit_hidenodeutil": 0,
  "vit_hidelist": 0,
  "vit_hidemisc": 0,
  "edn_hideutil": 0,
  "edn_hideedev": 0,
  "nw_nojunk": 0,
  "num_newwus": 15,
  "collapsedNodelets": ""
}
```

#### Allowed Preferences

The full allowlist (about 70 keys) is the `allowed_preferences` attribute in `ecore/Everything/API/preferences.pm`: List preferences have an enumerated set of values, String preferences a regex. Beyond the nodelet keys below it covers the Settings page options (look-and-feel, writeup hints, vote/C! safety, message and notification toggles, `GPoptout`, …), nodelet state (`nodetrail`, `nodeletusergroup`, ReadThis section toggles), and a few tool-specific keys (`userstyle`, `customstyle` up to 50,000 chars, `EDD_Sort`, `ListNodesOfType_Type`, `sqlprompt_wrap`, `tiptap_editor_raw`, editor-tool display keys `killfloor_showlinks`/`hidenodenotes`). Some examples:

**UI Visibility Preferences (0 = show, 1 = hide):**
* **vit_hidemaintenance** - Hide maintenance nodelet (default: 0)
* **vit_hidenodeinfo** - Hide node info nodelet (default: 0)
* **vit_hidenodeutil** - Hide node utilities nodelet (default: 0)
* **vit_hidelist** - Hide list nodelet (default: 0)
* **vit_hidemisc** - Hide miscellaneous nodelet (default: 0)
* **edn_hideutil** - Hide editor utilities (default: 0)
* **edn_hideedev** - Hide e2dev utilities (default: 0)
* **nw_nojunk** - Hide junk from new writeups (default: 0)

**Display Preferences:**
* **num_newwus** - Number of new writeups to display (default: 15, allowed: 1, 5, 10, 15, 20, 25, 30, 40)

**State Preferences:**
* **collapsedNodelets** - String containing collapsed nodelet state (default: empty string, accepts any string matching regex /.?/)

### /api/preferences/set

Sets one or more user preferences. Accepts a JSON POST body with preference key-value pairs to update. Multiple preferences can be set in a single request.

**POST Parameters:**

Accepts a JSON object with one or more preference keys and their new values:

```json
{
  "vit_hidenodeinfo": 1,
  "num_newwus": 25,
  "collapsedNodelets": "epicenter!readthis!"
}
```

**Validation:**
* All preference keys must be in the allowed preferences list
* All values must match their allowed values (specific list for List preferences, regex pattern for String preferences)
* If any key or value fails validation, the entire request is rejected with `{"success": 0, "error": "Invalid preference value"}` (HTTP 200); an empty body returns `"No preferences provided"`
* No partial updates occur on validation failure

**Special Behavior:**
* Setting a List preference to its default value will delete the preference from the user's stored settings
* Setting a String preference to an empty string or whitespace-only string will delete the preference
* Deleted preferences will return their default values on subsequent GET requests

**Returns:**

On success (200 OK), returns the same structure as GET /api/preferences/get with all current preference values, including the newly updated ones.

On validation failure (200 with `success: 0`), no preferences are updated.

**Example Request:**

```bash
curl -X POST https://everything2.com/api/preferences/set \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"vit_hidenodeinfo": 1, "num_newwus": 25}'
```

**Example Response (200 OK):**

```json
{
  "vit_hidemaintenance": 0,
  "vit_hidenodeinfo": 1,
  "vit_hidenodeutil": 0,
  "vit_hidelist": 0,
  "vit_hidemisc": 0,
  "edn_hideutil": 0,
  "edn_hideedev": 0,
  "nw_nojunk": 0,
  "num_newwus": 25,
  "collapsedNodelets": ""
}
```

### POST /api/preferences/notifications

Saves the user's notification subscriptions. Body: `{ "notifications": { "<notification node_id>": 1, ... } }`; every key must be the id of a `notification` node. Stored in the user's `settings` var. Returns `{success: 1}`; errors are 200 with `{success: 0, error, message}` (`invalid_data`, `invalid_notifications`, `invalid_notification_id`, `notification_not_found`, `update_failed`).

### GET /api/preferences/macros

The caller's chatterbox macros, by name: `{success: 1, macros: [{name, text}]}`. A guest has none.

### POST /api/preferences/admin

**Editors only** (Admin Settings). Body: `{ "settings": { <allowlisted key>: value, ... }, "macros": { "<name>": "text", ... } }`. Settings are validated against the same allowlist (invalid entries are skipped). Macro names are limited to `room`, `newbie`, `html`, `wukill`, `nv`, `misc1`, `misc2`; values are cleaned to printable ASCII, capped at 768 chars, and an empty value deletes the macro. Returns `{success: 1}`; non-editors get `{success: 0, error}`.

## Node Notes

**Test Coverage: ✅ 100%** (3/3 endpoints tested - t/021_nodenotes_api.t)

Current version: *1 (beta)*

Retrieves editor notes attached to nodes. Node notes are annotations that editors can add to any node to track issues, coordinate work, or provide context. The API returns notes for the requested node and may include related notes (e.g., for writeups, includes parent e2node notes; for e2nodes, includes all child writeup notes).

All node notes methods require editor privileges and return 401 Unauthorized for non-editors.

### /api/nodenotes/:node_id

Returns all notes for the specified node, following the database relationship patterns:

- **For documents and other simple nodes**: Returns notes directly attached to the node
- **For writeups**: Returns notes for the writeup AND its parent e2node
- **For e2nodes**: Returns notes for the e2node AND all its child writeups

**URL Parameters:**
* **node_id** - The node_id to retrieve notes for (required, must be numeric)

**Returns:**

200 OK with JSON object containing:

```json
{
  "node_id": 123,
  "node_title": "Example Node",
  "node_type": "writeup",
  "count": 2,
  "notes": [
    {
      "nodenote_id": 456,
      "nodenote_nodeid": 123,
      "notetext": "This writeup needs cleanup",
      "noter_user": 789,
      "timestamp": "2025-11-21 12:34:56"
    },
    {
      "nodenote_id": 457,
      "nodenote_nodeid": 100,
      "notetext": "Parent e2node note",
      "noter_user": 790,
      "timestamp": "2025-11-20 10:15:30",
      "node_title": "Parent E2node Title",
      "node_type": "e2node"
    }
  ]
}
```

**Response Keys:**

Top-level keys:
* **node_id** - The requested node_id
* **node_title** - Title of the requested node
* **node_type** - Type of the requested node
* **count** - Total number of notes returned
* **notes** - Array of note objects

Note object keys:
* **nodenote_id** - Unique identifier for this note
* **nodenote_nodeid** - The node_id this note is attached to (may differ from requested node_id for related notes)
* **notetext** - The text content of the note
* **noter_user** - The user_id of the editor who created the note (0 for system notes)
* **noter_username** - (Optional) The username of the editor who created the note (only present for modern format notes where noter_user > 1)
* **timestamp** - When the note was created (ISO 8601 format)
* **legacy_format** - (Optional) If set to 1, indicates this is a legacy format note where the author was encoded directly in the notetext string. When present, noter_username will NOT be included and the full notetext should be displayed as-is
* **node_title** - (Optional) Title of the node if this is a related note (e.g., parent e2node title when viewing writeup notes)
* **node_type** - (Optional) Type of the node if this is a related note
* **author_user** - (Optional) The author_user field when querying e2node notes (included for writeup author context)

**Error Responses:**

* **400 Bad Request** - Invalid node_id (not numeric)
  ```json
  { "error": "Invalid node_id" }
  ```

* **401 Unauthorized** - User is not an editor

* **404 Not Found** - Node does not exist
  ```json
  { "error": "Node not found" }
  ```

**Example Request:**

```bash
curl https://everything2.com/api/nodenotes/123 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Node notes use specialized queries based on node type for efficiency
- System notes (noter_user = 0) are displayed with a bullet (•) instead of a deletion checkbox
- Notes are ordered by nodenote_nodeid, then timestamp
- The notes are the node's `editor_notes`, the same ones the page itself loads with
- **Legacy format notes**: In the early history of E2, node notes did not have a proper foreign key to the noter user. Instead, the author was encoded directly in the notetext string (e.g., "[username[user]]: note text"). These legacy notes have `noter_user = 1` as a placeholder value. When the API detects `noter_user = 1`, it sets `legacy_format = 1` and does NOT populate the `noter_username` field. Clients should display the full notetext as-is for legacy notes, as it contains the author attribution

### POST /api/nodenotes/:node_id/create

Adds a new note to the specified node and returns the updated list of all notes for that node.

**URL Parameters:**
* **node_id** - The node_id to add a note to (required, must be numeric)

**Request Body:**

JSON object with:

```json
{
  "notetext": "This is a new note"
}
```

**Request Keys:**
* **notetext** - The text content of the note (required, cannot be empty)

**Returns:**

200 OK with the same JSON structure as GET /api/nodenotes/:node_id, containing the updated list of all notes including the newly created note.

**Error Responses:**

* **400 Bad Request** - Invalid node_id, missing notetext, or empty notetext
  ```json
  { "error": "Invalid node_id" }
  { "error": "Missing notetext in request body" }
  { "error": "Note text cannot be empty" }
  ```

* **401 Unauthorized** - User is not an editor

* **404 Not Found** - Node does not exist
  ```json
  { "error": "Node not found" }
  ```

* **500 Internal Server Error** - Failed to create note in database
  ```json
  { "error": "Failed to create note" }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/nodenotes/123/create \
  -H "Cookie: userpass=..." \
  -H "Content-Type: application/json" \
  -d '{"notetext": "Needs copyediting"}'
```

**Implementation Notes:**

- The noter_user is automatically set to the current logged-in editor
- The timestamp is automatically set to the current time (NOW())
- After creating the note, returns the full updated notes list for the node
- Notes are permanently stored in the nodenote table

### DELETE /api/nodenotes/:node_id/:note_id/delete

Deletes a specific note and returns the updated list of remaining notes for the node. Any editor can delete anyone's note; each deletion goes in the security log with the note's text (#4948).

**URL Parameters:**
* **node_id** - The node_id the note belongs to (required, must be numeric)
* **note_id** - The nodenote_id to delete (required, must be numeric)

**Returns:**

200 OK with the same JSON structure as GET /api/nodenotes/:node_id, containing the updated list of remaining notes after deletion.

**Error Responses:**

* **400 Bad Request** - Invalid node_id or note_id (not numeric)
  ```json
  { "error": "Invalid node_id" }
  { "error": "Invalid note_id" }
  ```

* **401 Unauthorized** - User is not an editor

* **200 with `success: 0`** - A note the site wrote itself (e.g. "Restored from Node Heaven"), which only an admin can delete
  ```json
  { "success": 0, "error": "Only an admin can delete the site's own notes" }
  ```

* **404 Not Found** - Node or note does not exist, or note is not associated with this node
  ```json
  { "error": "Node not found" }
  { "error": "Note not found" }
  { "error": "Note not associated with this node" }
  ```

* **500 Internal Server Error** - Failed to delete note from database
  ```json
  { "error": "Failed to delete note" }
  ```

**Example Request:**

```bash
curl -X DELETE https://everything2.com/api/nodenotes/123/456/delete \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Editors can only delete their own notes unless they are admins
- Admins can delete any note regardless of author
- The API verifies that the note actually belongs to the specified node (including e2node/writeup relationships)
- After deletion, returns the full updated notes list for the node
- Deletion is permanent and cannot be undone

## Favorites

**Test Coverage: ✅ 100%** (4/4 endpoints tested - t/089_favorites_api.t)

Current version: *1 (beta)*

Manages favorite users (following). Favorites allow users to follow other users and receive notifications when they post new writeups (shown in the Favorite Noders nodelet).

This is distinct from the "unfavorite" system (hiding writeups from New Writeups) which is managed by the userinteractions API.

All favorites methods require logged-in users and return 401 Unauthorized for Guest User.

### GET /api/favorites

Returns all users the current user has favorited.

**Response:**

```json
{
  "success": 1,
  "favorites": [
    {"node_id": 123, "title": "username1"},
    {"node_id": 456, "title": "username2"}
  ]
}
```

### GET /api/favorites/:id

Returns the favorite status for a specific user.

**Response:**

```json
{
  "success": 1,
  "node_id": 123,
  "title": "username",
  "is_favorited": 1
}
```

**Errors:**
- Returns `{"success": 0, "error": "User not found"}` if the target user doesn't exist

### POST /api/favorites/:id/action/favorite

Adds a user to the current user's favorites list (follow).

**Response:**

```json
{
  "success": 1,
  "node_id": 123,
  "title": "username",
  "is_favorited": 1
}
```

If already favorited:
```json
{
  "success": 1,
  "node_id": 123,
  "title": "username",
  "is_favorited": 1,
  "message": "Already favorited"
}
```

**Errors:**
- Returns `{"success": 0, "error": "Cannot favorite yourself"}` when trying to favorite own user
- Returns `{"success": 0, "error": "User not found"}` if the target user doesn't exist

### POST /api/favorites/:id/action/unfavorite

Removes a user from the current user's favorites list (unfollow).

**Response:**

```json
{
  "success": 1,
  "node_id": 123,
  "title": "username",
  "is_favorited": 0
}
```

**Errors:**
- Returns `{"success": 0, "error": "User not found"}` if the target user doesn't exist

## Chatroom

**Test Coverage: ✅ 100%** (3/3 endpoints tested - t/035_chatroom_api.t)

Current version: *1 (beta)*

Manages chatroom operations including room changes, visibility (cloak) status, and room creation. The room-change/cloak/create endpoints return the full `otherUsersData` structure to enable real-time UI updates without page reloads. Errors here still use 4xx/5xx statuses with a JSON `{error}` body unless noted.

All chatroom methods except `GET /api/chatroom/rooms` require logged-in users and return 401 Unauthorized for Guest User (`go_outside` answers 200).

### GET /api/chatroom

Returns the current `otherUsersData` structure (see below) for the caller — the Other Users nodelet refresh — plus `room_name` and `room_topic`, so the chatterbox follows a room change made in another tab.

### POST /api/chatroom/lock_room

**Admins only.** Body: `{ "room_id": 123, "locked": 1 }`. Sets the room's `roomlocked` flag; returns `{success: 1, room_id, roomlocked}`. 403 for non-admins, 400 for a missing room_id, 404 for an unknown room.

### POST /api/chatroom/go_outside

**Test Coverage: ✅** ([t/480_data_pages.t](../t/480_data_pages.t))

What opening the Go Outside page does: moves the caller to room 0. No body. Returns `{success: 1, room_name, room_topic, otherUsersData}`. Someone whose `lockedin` time is still to run stays where they are, unless they're an editor or a chanop: `{success: 0, locked_in: 1, remaining_time (minutes), error}`. Always HTTP 200, for a guest and for a GET too (`success: 0`).

### POST /api/chatroom/change_room

Changes the current user's chatroom. Users can move between different chat rooms or go "outside" (the main lobby).

**POST Data (JSON):**
* **room_id** - The node_id of the room to enter, or 0 for "outside" (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Changed to room: The Living Room",
  "room_id": 12345,
  "room_title": "The Living Room",
  "otherUsersData": {
    "userCount": 42,
    "currentRoom": "The Living Room",
    "currentRoomId": 12345,
    "rooms": [...],
    "availableRooms": [...],
    "canCloak": 1,
    "isCloaked": 0,
    "suspension": null,
    "canCreateRoom": 1,
    "createRoomSuspended": 0
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **message** - Success message with room name
* **room_id** - The room_id the user is now in
* **room_title** - The title of the room, or "outside"
* **otherUsersData** - Complete Other Users nodelet data structure (see below)

**Error Responses:**

* **400 Bad Request** - Missing room_id
  ```json
  { "error": "room_id is required" }
  ```

* **401 Unauthorized** - User is not logged in
  ```json
  { "error": "Guests cannot change rooms" }
  ```

* **403 Forbidden** - User doesn't have permission or is suspended
  ```json
  { "error": "This user cannot change rooms" }
  { "error": "You cannot enter this room" }
  { "error": "You are locked here for 3600 seconds" }
  { "error": "You are locked here indefinitely" }
  ```

* **404 Not Found** - Room doesn't exist
  ```json
  { "error": "Room not found" }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/chatroom/change_room \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"room_id": 12345}'
```

**Implementation Notes:**

- Room ID 0 is a special value meaning "outside" (main lobby)
- Checks whether the room `admits` them before allowing room change
- Checks for room change suspensions (temporary or indefinite)
- Returns full `otherUsersData` to enable UI refresh without page reload
- Updates user's `in_room` field in database

### POST /api/chatroom/set_cloaked

Toggles the user's visibility status in the chatroom. Cloaked (invisible) users can only be seen by editors, chanops, and users with infravision.

**POST Data (JSON):**
* **cloaked** - Boolean (1/0) for invisible/visible status (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "You are now cloaked",
  "cloaked": 1,
  "otherUsersData": {
    "userCount": 42,
    "currentRoom": "The Living Room",
    "currentRoomId": 12345,
    "rooms": [...],
    "availableRooms": [...],
    "canCloak": 1,
    "isCloaked": 1,
    "suspension": null,
    "canCreateRoom": 1,
    "createRoomSuspended": 0
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **message** - Success message indicating new status
* **cloaked** - Boolean (1/0) confirming new cloak status
* **otherUsersData** - Complete Other Users nodelet data structure (see below)

**Error Responses:**

* **400 Bad Request** - Missing cloaked parameter
  ```json
  { "error": "cloaked parameter is required" }
  ```

* **401 Unauthorized** - User is not logged in
  ```json
  { "error": "Guests cannot cloak" }
  ```

* **403 Forbidden** - User doesn't have cloak permission (only when cloaking; anyone signed in can uncloak)
  ```json
  { "error": "You do not have permission to cloak" }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/chatroom/set_cloaked \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"cloaked": 1}'
```

**Implementation Notes:**

- Only users with cloak permission can use this endpoint (checked via `can_cloak`)
- Updates the user's `visible` field in the room table
- Returns full `otherUsersData` to enable UI refresh without page reload
- Cloaked users are hidden from normal users but visible to editors/chanops/infravision users

### GET /api/chatroom/rooms

Every room, by name: `{ rooms: [{node_id, title}] }`. Open to guests.

### GET /api/chatroom/may_create_room

Whether the caller could create a room: `{ can_create, is_suspended, required_level, user_level }`. Logged-in members.

### POST /api/chatroom/create_room

Creates a new chatroom and automatically moves the creating user into it.

**POST Data (JSON):**
* **room_title** - Title for the new room (required, max 80 characters)
* **room_doctext** - Optional description for the room (optional)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Room created successfully",
  "room_id": 67890,
  "room_title": "My New Chat Room",
  "otherUsersData": {
    "userCount": 1,
    "currentRoom": "My New Chat Room",
    "currentRoomId": 67890,
    "rooms": [...],
    "availableRooms": [...],
    "canCloak": 1,
    "isCloaked": 0,
    "suspension": null,
    "canCreateRoom": 1,
    "createRoomSuspended": 0
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **message** - Success message
* **room_id** - The node_id of the newly created room
* **room_title** - The title of the newly created room
* **otherUsersData** - Complete Other Users nodelet data structure with user now in new room

**Validation:**
* `room_title` is required and cannot be empty or whitespace-only
* `room_title` must be 80 characters or less, and can't be a reserved name
* `room_title` must be unique (no existing room with same title)
* User must have sufficient level or be admin/chanop
* User must not be suspended from creating rooms

**Error Responses:**

* **400 Bad Request** - Invalid request data
  ```json
  { "error": "Request body is required" }
  { "error": "room_title is required and cannot be empty" }
  { "error": "Room title must be 80 characters or less" }
  ```

* **401 Unauthorized** - User is not logged in
  ```json
  { "error": "Guests cannot create rooms" }
  ```

* **403 Forbidden** - User doesn't have permission or is suspended
  ```json
  { "error": "This user cannot create rooms" }
  { "error": "Too young, my friend. You need level 5 to create rooms." }
  { "error": "You have been suspended from creating new rooms" }
  ```

* **200 OK with only an `error` key** - Room title already exists (or you're already in it)
  ```json
  { "error": "A room with this title already exists" }
  { "error": "You are already in this room" }
  ```

* **500 Internal Server Error** - Room creation failed
  ```json
  { "error": "Room nodetype not found" }
  { "error": "Failed to create room" }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/chatroom/create_room \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"room_title": "Poetry Corner", "room_doctext": "A place for poetry lovers"}'
```

**Implementation Notes:**

- Checks user level against `create_room_level` configuration (default 0)
- Admins and chanops can always create rooms regardless of level
- Checks for room creation suspension via `$user->is_suspended('room')`
- Creates room node with type "room"
- Sets `roomlocked` to 0 (unlocked) by default
- Automatically moves creating user into the new room 
- Returns full `otherUsersData` to enable UI refresh without page reload
- New room is immediately added to available rooms list

### otherUsersData Structure

All chatroom endpoints return the complete `otherUsersData` object to enable real-time UI updates. This structure contains all information needed to render the Other Users nodelet:

```json
{
  "userCount": 42,
  "currentRoom": "The Living Room",
  "currentRoomId": 12345,
  "rooms": [
    {
      "title": "The Living Room",
      "users": [
        {
          "userId": 100,
          "username": "alice",
          "displayName": "alice",
          "isCurrentUser": 0,
          "flags": [
            {"type": "god"},
            {"type": "newuser", "days": 5, "veryNew": 1}
          ],
          "action": {
            "type": "action",
            "verb": "juggling",
            "noun": "a carrot"
          }
        }
      ]
    },
    {
      "title": "Outside",
      "users": [...]
    }
  ],
  "availableRooms": [
    {"room_id": 0, "title": "outside"},
    {"room_id": 12345, "title": "The Living Room"},
    {"room_id": 67890, "title": "Poetry Corner"}
  ],
  "canCloak": 1,
  "isCloaked": 0,
  "suspension": null,
  "canCreateRoom": 1,
  "createRoomSuspended": 0
}
```

**otherUsersData Keys:**
* **userCount** - Total number of users visible to current user
* **currentRoom** - Title of user's current room (empty string if outside)
* **currentRoomId** - node_id of current room (0 if outside)
* **rooms** - Array of room objects with user lists
* **availableRooms** - Array of rooms user can enter
* **canCloak** - Boolean (1/0) whether user can toggle invisibility
* **isCloaked** - Boolean (1/0) current cloak status
* **suspension** - Object with suspension details or null
  * **type** - "temporary" or "indefinite"
  * **seconds_remaining** - Seconds until suspension ends (temporary only)
* **canCreateRoom** - Boolean (1/0) whether user can create rooms
* **createRoomSuspended** - Boolean (1/0) whether user is suspended from creating rooms

**User Object Keys:**
* **userId** - User's node_id
* **username** - User's account name
* **displayName** - Display name (may differ for Halloween costumes)
* **isCurrentUser** - Boolean (1/0) if this is the current user
* **flags** - Array of flag objects:
  * **type** - "newuser", "god", "editor", "chanop", "borged", "invisible", "room"
  * Additional fields vary by flag type (e.g., "days" for newuser, "roomId" for room)
* **action** - Optional user action object:
  * **type** - "action" or "recent"
  * For "action": **verb** and **noun** fields
  * For "recent": **nodeId**, **nodeTitle**, **parentTitle** fields

## Votes, Cools & Bookmarks

All of these follow the 200 convention (`{success: 0, error}` on failure).

### POST /api/vote/writeup/:id

Casts (or changes) a vote. Body: `{ "weight": 1 }` (upvote) or `{ "weight": -1 }` (downvote). Logged-in users only; you can't vote on your own writeup, repeat the same vote, or vote with no votes left (changing a vote you've already cast uses none). Webster definitions and writeups marked `prevent_vote` (on the writeup or its e2node) take no votes (`error: "This writeup can't be voted on"`; the writeup's data carries `unvotable: 1` so the page shows no vote buttons), and a member whose voting is suspended is refused. A changed vote keeps its original `votetime` and records `revotetime`. Returns `{success: 1, message, writeup_id, weight, votes_remaining, reputation, upvotes, downvotes}` (reputation figures are returned because you've now voted). An upvote gives the author 1 XP, taken back if you change it to a downvote; a new vote also has a chance (`voterExpChance` in the `vote settings` node) of earning you 1 GP.

### GET /api/reputation/votes?writeup_id=N

Vote breakdown over time for a writeup. Visible to the writeup's author, users who have voted on it, and admins; others get `{success: 0, error: "Access denied"}`. Returns `{success: 1, data: {writeup_id, writeup, author, ...}}`.

### POST /api/cool/writeup/:id

Awards a C! to a writeup. Logged-in users with C!s remaining; not on your own writeup, and only once per writeup. Returns `{success: 1, message, writeup_id, cools_remaining}`.

### POST /api/cool/edcool/:id · GET /api/cool/edcool/:id/status

**Editors only.** Toggles the editor cool (star) on any coolable node, returning `{success: 1, action: "cooled"|"uncooled", edcooled, edcooled_by?, can_uncool?}`; the status route reports the current state, with `edcooled_by` and `can_uncool` when cooled. A cool links the node to the editor (`coollink`, `to_node` = the editor: Editor Endorsements, "cooled by") and adds it to the `coolnodes` group (Page of Cool); cooling an e2node has Cool Man Eddie tell its writeup authors, unless they set `no_coolnotification`. Only the editor who cooled a node can uncool it, unless it is an e2node with no writeups or that editor is no longer an editor (`{success: 0, error: "Only the editor who cooled this node can uncool it"}`). Uncooling removes the link and takes the node off `coolnodes`.

### POST /api/cool/bookmark/:id · GET /api/cool/bookmark/:id/status

Toggles a bookmark on any node for the logged-in user, returning `{success: 1, action: "bookmarked"|"unbookmarked", bookmarked}` (bookmarking a writeup or e2node sends its author(s) a Cool Man Eddie message naming the bookmarker, unless the author opted out (`no_bookmarknotification`) or the bookmarker did (`no_bookmarkinformer`); with the bookmarker's `anonymous_bookmark`, or to an author ignoring the bookmarker, the message leaves the name out); the status route reports the current state.

### POST /api/ilikeit/writeup/:id · GET /api/ilikeit/status/:id

The guest "I like it!" button. **Guests only** (logged-in users are told to vote or C! instead); one like per writeup per client address. `status` returns `{success: 1, available, already_liked?, reason?}` so the button can hide itself. A like notifies the author unless they've opted out.

## New Writeups

**Test Coverage: ✅ 100%** (1/1 endpoints tested - t/313_new_writeups_lists.t)

### /api/newwriteups/logs

The New Logs nodelet's list, in the same form: the 20 most recent logs, including those hidden from New Writeups (where daylogs start). Junk ones are for editors only.

### /api/newwriteups

Returns a JSON array of new writeups (a bare array, not wrapped in `{success}`), read from the `newwriteups` DataStash and filtered for the caller: the 40 most recent the caller may see. It leaves out writeups by users the caller has unfavorited, and shows hidden (`notnew`) and junk writeups only to editors. Takes no parameters (the display count comes from the `num_newwus` preference on the client).

New writeups keys:
* **node_id** - Node ID
* **title** - Title of the writeup
* **writeuptype** - Type of the writeup (person, place, thing, how-to, etc)
* **author** - Node reference for the author
* **parent** - Node reference for the parent e2node
* **is_log** - Whether the node is a log of some type (daylog, ed log, etc)
* **notnew** - If you are an editor, whether the node was hidden from new writeups
* **is_junk** - Junk flag (editors see these entries)
* **hasvoted** - (logged-in users) whether you've voted on it

## Hide Writeups

**Test Coverage: ✅ 100%** (2/2 endpoints tested - t/028_hidewriteups_api.t)

Current version: *1 (beta)*

Controls visibility of writeups in the New Writeups list. Editors can hide writeups from appearing in New Writeups (useful for removing junk, spam, or placeholder writeups) or show them again if they were previously hidden. This toggles the `notnew` flag on writeup nodes.

All hide writeups methods require editor privileges and return 401 Unauthorized for non-editors.

### POST /api/hidewriteups/:id/action/hide

Hides the specified writeup from the New Writeups list by setting its `notnew` flag to 1.

**URL Parameters:**
* **id** - The node_id of the writeup to hide (required, must be a writeup type)

**Returns:**

200 OK with JSON object containing:

```json
{
  "node_id": 123456,
  "notnew": true
}
```

**Response Keys:**
* **node_id** - The node_id of the writeup
* **notnew** - Boolean indicating the writeup is now hidden (always `true` for this endpoint)

**Error Responses:**

* **401 Unauthorized** - User is not an editor, or the node doesn't exist or is not a writeup type

**Example Request:**

```bash
curl -X POST https://everything2.com/api/hidewriteups/123456/action/hide \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Only works on writeup type nodes
- Updates the New Writeups data cache immediately after hiding
- Hidden writeups will no longer appear in the public New Writeups list
- Editors can still see hidden writeups in New Writeups with the `notnew` flag displayed
- This is commonly used to filter out junk, spam, or very short writeups from New Writeups

### POST /api/hidewriteups/:id/action/show

Shows the specified writeup in the New Writeups list by setting its `notnew` flag to 0.

**URL Parameters:**
* **id** - The node_id of the writeup to show (required, must be a writeup type)

**Returns:**

200 OK with JSON object containing:

```json
{
  "node_id": 123456,
  "notnew": false
}
```

**Response Keys:**
* **node_id** - The node_id of the writeup
* **notnew** - Boolean indicating the writeup is now visible (always `false` for this endpoint)

**Error Responses:**

* **401 Unauthorized** - User is not an editor, or the node doesn't exist or is not a writeup type

**Example Request:**

```bash
curl -X POST https://everything2.com/api/hidewriteups/123456/action/show \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Only works on writeup type nodes
- Updates the New Writeups data cache immediately after showing
- Writeup will reappear in the New Writeups list (if it's still within the time/count window)
- This can be used to undo an accidental hide operation

## Polls

**Test Coverage: ✅ 100%** (2/2 endpoints tested - t/034_poll_api.t)

Current version: *1 (beta)*

Enables interactive poll voting functionality. Users can vote on active polls and administrators can manage poll votes for testing and maintenance purposes.

### POST /api/poll/vote

Submits a vote on an active poll. Each member gets one vote per poll.

**POST Data (JSON):**
* **poll_id** - The node_id of the poll (required)
* **choice** - The zero-based index of the selected option (required, must be a valid integer within the poll's option range)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": true,
  "message": "Vote recorded successfully",
  "poll": {
    "node_id": 2205828,
    "title": "What is your favorite programming language?",
    "poll_author": 113,
    "author_name": "root",
    "question": "What is your favorite programming language?",
    "options": ["Perl", "JavaScript", "Python", "Ruby", "Go", "Rust"],
    "poll_status": "current",
    "e2poll_results": [5, 4, 6, 1, 2, 2],
    "totalvotes": 21,
    "userVote": 0
  }
}
```

**Response Keys:**
* **success** - Boolean indicating vote was recorded
* **message** - Success message
* **poll** - Updated poll object with:
  * **node_id** - Poll node ID
  * **title** - Poll title
  * **poll_author** - Author's node_id
  * **author_name** - Author's username
  * **question** - Poll question text
  * **options** - Array of poll option strings
  * **poll_status** - Poll status (current, open, closed, new)
  * **e2poll_results** - Array of vote counts for each option
  * **totalvotes** - Total number of votes cast
  * **userVote** - The user's vote (0-based index)

**Error Responses:**

* **200** `{success: 0, error: "You have already voted on this poll", previous_vote: N}` - the member has already voted
* **200** `{success: 0, error: "You must be logged in to vote"}` - guest
* **400 Bad Request** - Missing required fields, invalid choice, or poll not open for voting (older-style, `{error}` body)
* **404 Not Found** - Poll doesn't exist

**Example Request:**

```bash
curl -X POST https://everything2.com/api/poll/vote \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"poll_id": 2205828, "choice": 0}'
```

**Implementation Notes:**

- Checks poll status (must be "current" or "open")
- Validates choice is within valid range (0 to number of options - 1)
- One vote per member per poll: the `pollvote` row is unique per voter and poll, so only an insert that adds a row counts
- After a vote the tally (`e2poll_results`, `totalvotes`) is recounted from `pollvote` under a per-poll lock and written with `updateNode()`, so caches on other workers refresh
- Returns updated poll data so UI can refresh without additional request

### POST /api/poll/delete_vote

**Admin-only endpoint** for deleting poll votes. Useful for testing, maintenance, and correcting vote data.

**Authorization Required:** God-level permissions (admin access)

**POST Data (JSON):**
* **poll_id** - The node_id of the poll (required)
* **voter_user** - The node_id of the user whose vote to delete (optional - if omitted, deletes ALL votes for the poll)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": true,
  "message": "Deleted 1 vote(s)",
  "deleted_count": 1,
  "poll_id": 2205828,
  "new_total": 20,
  "e2poll_results": [12, 8]
}
```

**Response Keys:**
* **success** - Boolean indicating operation succeeded
* **message** - Description of deletion
* **deleted_count** - Number of votes deleted
* **poll_id** - Poll node ID
* **new_total** - Updated total vote count after deletion
* **e2poll_results** - Votes for each choice, after the deletion

**Error Responses:**

* **400 Bad Request** - Missing required `poll_id` field
* **403 Forbidden** - User does not have admin permissions
* **404 Not Found** - Poll doesn't exist

**Example Request:**

```bash
# Delete specific user's vote
curl -X POST https://everything2.com/api/poll/delete_vote \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"poll_id": 2205828, "voter_user": 2205741}'

# Delete all votes for a poll
curl -X POST https://everything2.com/api/poll/delete_vote \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"poll_id": 2205828}'
```

**Implementation Notes:**

- Requires admin permissions (`is_admin`)
- Automatically recalculates vote counts after deletion
- Uses `updateNode()` to properly invalidate cache
- Can delete a single user's vote or all votes for a poll
- Commonly used in test suites to ensure idempotent test runs
- Useful for correcting accidental votes or cleaning up test data

## Wheel of Surprise

**Test Coverage: ✅ 100%** (1/1 endpoints tested - t/045_wheel_api.t)

Current version: *1 (beta)*

The Wheel of Surprise API enables users to spin a virtual wheel and receive random prizes. Users spend 5 GP per spin and can win GP, easter eggs, tokens, C!s, or nothing. All endpoints return updated user stats to enable real-time UI updates without page reloads.

All wheel methods require logged-in users and return 403 Forbidden for Guest User (an older-style 4xx endpoint; the body still carries `{success: 0, error}`).

### POST /api/wheel/spin

Spins the Wheel of Surprise and awards a random prize. Deducts the 5 GP spin cost, increments spin counter, and returns the prize result along with updated user stats.

**POST Data:**

No request body required - this endpoint accepts an empty POST request.

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "100 GP! Sweet!",
  "prizeType": "gp",
  "user": {
    "GP": 145,
    "spinCount": 42
  },
  "vars": {
    "cools": 3,
    "tokens": 7,
    "easter_eggs": 12
  }
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **message** - Prize result message for display (may contain E2 link syntax like `[node|text]`)
* **prizeType** - Type of prize awarded: "gp", "easter_egg", "token", "cool", "refund", or "nothing"
* **user** - Updated user stats object:
  * **GP** - User's current GP balance after the spin
  * **spinCount** - Total number of times user has spun the wheel
* **vars** - Updated user inventory:
  * **cools** - Number of C!s user currently has
  * **tokens** - Number of tokens user currently has
  * **easter_eggs** - Number of easter eggs user currently has

**Prize Distribution:**

The wheel draws a random number 0-9999 (thresholds in `Everything::API::wheel::spin`):

* **~39.6%** - Nothing (0-3914, plus 5200-5239; some with joke prizes)
* **~10.4%** - Easter eggs (3915-4949; one "ostrich egg" is worth 3)
* **0.5%** - C!s (4950-4999; 5 C!s at 4999)
* **~1.0%** - Big GP: 500 GP (5000), 158 GP (5001-5005), 42 GP (5006-5010), 100 GP (5011-5099)
* **1.0%** - A token (5100-5199)
* **2.6%** - 25 GP (5240-5499)
* **10.0%** - 10 GP (5500-6499)
* **2.5%** - 6 GP (6500-6749)
* **22.5%** - Refund of the 5 GP (6750-8999)
* **10.0%** - 1 GP (9000-9999)

**Error Responses:**

* **403 Forbidden** - User is not logged in, has GP opt-out, or has insufficient GP
  ```json
  { "success": 0, "error": "You must be logged in to spin the wheel." }
  { "success": 0, "error": "Your vow of poverty does not allow you to gamble. You need to opt in to the GP System in order to spin the wheel." }
  { "success": 0, "error": "You need at least 5 GP to spin the wheel. Come back when you have GP to burn." }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/wheel/spin \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Spin cost is always 5 GP (there is no Halloween discount)
- Spins are serialized per member (the `one_at_a_time` guard), so balances are read fresh for each spin
- User must have GP opt-out disabled (`GPoptout` VARS setting)
- Prize messages are the same as the legacy delegation/document implementation
- Easter eggs, tokens, and C!s are stored in user VARS (persistent inventory)
- GP changes are saved to the user node immediately via `updateNode()`
- Spin count is tracked in `spin_wheel` VARS
- Achievement system is triggered after successful spin (if available)
- Security logging records each spin to the Wheel of Surprise node
- **Returns updated stats** so UI can refresh without page reload - client should update displayed GP, inventory counts, and spin counter from the response

**Frontend Integration:**

The response includes all data needed for the React component to update the UI:
- Update GP display from `user.GP`
- Update spin counter from `user.spinCount`
- Update inventory displays from `vars.cools`, `vars.tokens`, `vars.easter_eggs`
- Display prize message from `message` (use ParseLinks component for E2 link syntax)
- No page reload needed - all state updates from API response

**Prize Types:**

* **gp** - User won GP (various amounts from 1 to 500)
* **easter_egg** - User won one or more easter eggs
* **token** - User won a token
* **cool** - User won C!s (1 or 5)
* **refund** - User got their GP back (no net change)
* **nothing** - User won nothing (various humorous messages)

## Gift Shop

**Test Coverage: ✅ 100%** (10/10 endpoints tested - t/049_giftshop_api.t)

Current version: *1 (beta)*

The Gift Shop API enables users to purchase and give gifts using GP (Gold Points). Users can give stars, votes, C!s, easter eggs, and buy topic tokens. Different actions have different level requirements and costs.

All gift shop methods require logged-in users; guests get HTTP 200 with `{success: 0, error: "You must be logged in..."}`. Every validation failure (level, GP, recipient) is likewise 200 with `success: 0`. An unknown action path returns 404 `{error: "Unknown route"}`.

### GET /api/giftshop/status

Gets the user's current gift shop status including GP, inventory, and level.

**Returns:**

200 OK with JSON object:

```json
{
  "success": 1,
  "gp": 150,
  "level": 7,
  "votesLeft": 10,
  "coolsLeft": 2,
  "tokens": 1,
  "easterEggs": 3,
  "starCost": 45,
  "canBuyChing": true,
  "chingCooldownMinutes": 0,
  "topicSuspended": false,
  "gpOptOut": false,
  "lastTopicChange": { "time": "2026-12-01 10:00:00", "details": "someone changed room topic to 'tea'" }
}
```

`lastTopicChange` is the last room topic bought here, or `null`.

### POST /api/giftshop/star

Give a star to another user. Costs 25-75 GP based on user level (higher levels pay less).

**Level Requirement:** 1+

**Cost:** `75 - ((level - 1) * 5)` GP, minimum 25 GP

**POST Data:**

```json
{
  "recipient": "username",
  "color": "Gold",
  "reason": "Great writeup about tomatoes!"
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "a Gold Star has been awarded to username.",
  "newGP": 105
}
```

**Notes:**
- Sends Cool Man Eddie message to recipient
- Recipient's star count is incremented
- Security logged

### POST /api/giftshop/buyvotes

Buy additional votes with GP.

`amount` must be a whole number (a JSON number or digit string); anything else is refused with `{success: 0, error}`. Test: [t/263_giftshop_amounts.t](../t/263_giftshop_amounts.t).

**Level Requirement:** 2+

**Cost:** 1 GP per vote

**POST Data:**

```json
{
  "amount": 5
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "You purchased 5 votes.",
  "newGP": 95,
  "votesLeft": 15
}
```

**Notes:**
- Purchased votes expire at midnight like normal votes

### POST /api/giftshop/givevotes

Give votes to another user (up to 25 at a time). The recipient can't be yourself.

`amount` must be a whole number (a JSON number or digit string); anything else is refused with `{success: 0, error}`. Test: [t/263_giftshop_amounts.t](../t/263_giftshop_amounts.t).

**Level Requirement:** 9+

**Cost:** None (uses your existing votes)

**POST Data:**

```json
{
  "recipient": "username",
  "amount": 5,
  "anonymous": true
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "5 votes given to username.",
  "votesLeft": 5
}
```

**Notes:**
- Recipient's sanctity is incremented
- Sends Cool Man Eddie message (anonymous optional)

### POST /api/giftshop/giveching

Give a C! to another user. The recipient can't be yourself.

**Level Requirement:** 4+ (giver), 1+ (recipient)

**Cost:** None (uses your existing C!)

**POST Data:**

```json
{
  "recipient": "username",
  "anonymous": true
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "A C! has been given to username.",
  "coolsLeft": 1
}
```

### POST /api/giftshop/buyching

Buy a C! for 100 GP. 24-hour cooldown between purchases.

**Level Requirement:** 12+

**Cost:** 100 GP

**POST Data:**

No request body required.

**Returns:**

```json
{
  "success": 1,
  "message": "You purchased a C!",
  "newGP": 50,
  "coolsLeft": 3
}
```

**Error Response (cooldown active):**

```json
{
  "success": 0,
  "error": "You can only buy one C! every 24 hours. You can buy another in 3 hours, 45 minutes."
}
```

### POST /api/giftshop/buytoken

Buy a topic token for 25 GP.

**Level Requirement:** 6+

**Cost:** 25 GP

**POST Data:**

No request body required.

**Returns:**

```json
{
  "success": 1,
  "message": "You purchased a token.",
  "newGP": 75,
  "tokens": 2
}
```

### POST /api/giftshop/settopic

Set the room topic using a token.

**Level Requirement:** 6+ (or Editor)

**Cost:** 1 token (free for Editors)

**POST Data:**

```json
{
  "topic": "Welcome to Everything2!"
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "The topic has been updated.",
  "tokens": 0,
  "newTopic": "Welcome to Everything2!",
  "lastTopicChange": { ... }
}
```

**Notes:**
- `lastTopicChange` is who changed the topic last and when, as in `GET /api/giftshop/status`
- The `newTopic` field contains the sanitized topic that was set
- The frontend dispatches an `e2:roomTopicUpdate` event to immediately update the chatterbox display

**Error Response (suspended):**

```json
{
  "success": 0,
  "error": "Your topic privileges have been suspended."
}
```

### POST /api/giftshop/buyeggs

Buy easter eggs (1-5 at a time).

`amount` must be a whole number (a JSON number or digit string); anything else is refused with `{success: 0, error}`. Omitting it buys one egg. Test: [t/263_giftshop_amounts.t](../t/263_giftshop_amounts.t).

**Level Requirement:** 7+

**Cost:** 25 GP per egg

**POST Data:**

```json
{
  "amount": 5
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "You purchased 5 easter eggs.",
  "newGP": 75,
  "easterEggs": 8
}
```

### POST /api/giftshop/giveegg

Give an easter egg to another user. The recipient can't be yourself.

**Level Requirement:** 7+

**Cost:** None (uses your existing eggs)

**POST Data:**

```json
{
  "recipient": "username",
  "anonymous": true
}
```

**Returns:**

```json
{
  "success": 1,
  "message": "An easter egg has been given to username.",
  "easterEggs": 2
}
```

**Notes:**
- Sends Cool Man Eddie message (anonymous optional)

### Gift Shop Level Requirements Summary

| Action | Level | Cost |
|--------|-------|------|
| Give Star | 1+ | 25-75 GP |
| Buy Votes | 2+ | 1 GP/vote |
| Give C! | 4+ | 0 (uses your C!) |
| Buy Token | 6+ | 25 GP |
| Set Topic | 6+ | 1 token (free for editors) |
| Buy Eggs | 7+ | 25 GP/egg |
| Give Eggs | 7+ | 0 (uses your eggs) |
| Give Votes | 9+ | 0 (uses your votes) |
| Sanctify | 11+ (or editor) | 10 GP to the recipient (Sanctify page or chatterbox `/sanctify`) |
| Buy C! | 12+ | 100 GP (24hr cooldown) |

**GPoptout Note:** Users with GP opt-out enabled cannot use GP-spending features but can still give away existing inventory (votes, C!s, eggs).

## Sessions

**Test Coverage: ✅ 100%** (3/3 endpoints tested - t/002_sessions_api.t)

Current version: *1 (beta)*

Logs a user in

### /api/sessions

Returns the JSON encoded values associated with the current session

Keys:
* **display** - Contains private information about the session
  * **is_guest** - 1 or 0 depending on whether the user is a "logged in user". This is the preferred check other than the internal user "Guest User"
  * **infravision** - Person can see cloaked users
  * **powers** - Array of special powers the client can use to display more advanced tools. This is not shown if there are no special powers to display 
    * **ed** - User is an editor
    * **admin** - User is an admin
    * **chanop** - User is a channel operator
    * **client** - User is a client developer (Not given to admins by default for UI clarity)
    * **dev** - User is a site developer (Same as **client**)
  * **votesleft** - How many votes left the user has
  * **coolsleft** - How many C!s left the user has
  * **newxp** - Any new xp the user has gotten. Once this message is seen once, it goes away
  * **newgp** - Any new gp the user has gotten. Once this message is seen once, it goes away
  * **xp_to_level** - The amount of xp until the user reaches the next level
  * **writeups_to_level** - The number of writeups until the user reaches the next level
* **user** - If the user is not a guest, the node display of the user (as `/api/users/:id`)

### /api/sessions/create
Accepts a JSON POST with:
* **username** - Username of the user
* **passwd** - Password of the user
* **expires** - (optional) "Remember me" duration (e.g. `+1y`); without it the cookie is a session cookie

If the username/password are missing, 400 Bad Request is returned. If the credentials are wrong, 403 Forbidden is returned.

If the login was successful, the output of /api/sessions is returned, along with the cookie in the headers as Set-Cookie to continue the authentication.

### /api/sessions/delete
Tears down the current session. Not explicitly needed since no on-server state is kept for sessions. Simply deletes the cookie. Regardless of its current use, we recommend calling this in case any backend server state does need to be cleaned.

Returns the output of /api/sessions for the new current user, which is probably Guest User. Logging out Guest User has no other effect.

## System Utilities

**Test Coverage: ✅** ([t/060_systemutilities_api.t](../t/060_systemutilities_api.t))

### /api/systemutilities/roompurge

(Admin only) Kicks all users "offline" for the purposes of ONO messages (empties the `room` table). Desirable mostly for testing. Returns `{purged: <count>}`; 403 for non-admins.

## Developer Variables

**Test Coverage: ✅ 100%** (1/1 endpoints tested - t/024_developervars_api.t, t/058_developervars_api.t)

Current version: *1 (beta)*

Provides access to user preference variables (VARS) for developers. This endpoint is used in production by the Everything Developer nodelet, which displays a modal dialog showing the user's $VARS information for debugging and system visibility purposes.

All developer variables methods require developer privileges and return 401 Unauthorized for non-developers.

### GET /api/developervars/

Returns all user VARS (preferences/settings) for the currently logged-in user as a JSON object.

**Returns:**

200 OK with JSON object containing all user VARS as key-value pairs:

```json
{
  "vit_hidenodeinfo": "1",
  "num_newwus": "25",
  "collapsedNodelets": "epicenter!readthis!",
  "theme": "dark",
  "custom_setting_1": "value1",
  "custom_setting_2": "value2"
}
```

**Response Structure:**

The response is a flat JSON object where:
* **Keys** - Variable names from the user's VARS hash
* **Values** - Variable values (typically strings, but can be any JSON-serializable type)

**Error Responses:**

* **401 Unauthorized** - User is not a developer

**Example Request:**

```bash
curl https://everything2.com/api/developervars/ \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- This endpoint returns ALL variables stored in the user's VARS hash, not just the standard preferences exposed through `/api/preferences`
- VARS can contain various system-internal settings, user preferences, UI state, and custom variables
- This is a read-only endpoint - it does not provide a way to set variables (use `/api/preferences/set` for standard preferences)
- Developer privileges are required to access this endpoint to prevent unauthorized inspection of user settings
- **Production Usage**: Powers the Everything Developer nodelet's modal dialog that displays $VARS information for system visibility
- Useful for:
  - Real-time inspection of user settings and preferences
  - Debugging preference-related issues
  - Understanding what settings a user has configured
  - Verifying correct preference storage and retrieval
  - Development and testing of preference-dependent features

**Common VARS keys you might see:**

- **vit_hide*** - Visibility preferences for nodelets
- **edn_hide*** - Editor-specific visibility preferences
- **num_newwus** - Number of new writeups to display
- **nw_nojunk** - Hide junk from new writeups
- **collapsedNodelets** - State of collapsed nodelets
- **theme** - User theme preference
- Various other system and custom settings

## Personal Links

**Test Coverage: ✅ 100%** (4/4 endpoints tested - t/033_personallinks_api.t, 18 total tests)

Current version: *1 (beta)*

Manages user personal links - a customizable list of node titles displayed in the Personal Links nodelet. Personal links are separate from bookmarks and provide quick navigation to frequently visited pages. Each user can maintain their own ordered list with a maximum of 20 items OR 1000 characters total storage.

All personal links methods return 401 Unauthorized for Guest User.

### Business Logic: Limits and Validation

Personal Links enforces **dual limits** to prevent excessive storage:
- **Item Limit**: Maximum 20 links
- **Character Limit**: Maximum 1000 total characters across all link titles

**Limit Enforcement Strategy:**

The API uses "reduction-while-over-limit" logic to help users who are over limits get back under:

1. **Under Limits** (normal case)
   - Adding new links: ✅ Allowed
   - Updating links: ✅ Allowed
   - Deleting links: ✅ Allowed

2. **Over Limits BUT Reducing Usage**
   - Adding new links: ❌ Rejected (would increase usage)
   - Updating links: ✅ Allowed if new count/chars ≤ current count/chars
   - Deleting links: ✅ Always allowed (reduces usage)

3. **Over Limits AND Increasing Usage**
   - Adding new links: ❌ Rejected
   - Updating links: ❌ Rejected (would make it worse)
   - Deleting links: ✅ Always allowed

**Why This Matters:**

Users who are over the limit (e.g., from before limits were introduced) can still manage their links by:
- Deleting individual links via DELETE endpoint
- Updating the full list via UPDATE endpoint, as long as they reduce the count/characters

**Example Scenario:**
```
Current state: 25 links, 1200 characters (over both limits)

✅ DELETE /api/personallinks/delete/0        → Allowed (reduces to 24 links)
✅ POST /api/personallinks/update             → Allowed if new list has ≤25 items and ≤1200 chars
   {"links": ["link1", ..., "link22"]}         (reduced to 22 links, still over but improving)
❌ POST /api/personallinks/update             → Rejected (trying to increase)
   {"links": ["link1", ..., "link26"]}         (would go from 25 to 26 links)
❌ POST /api/personallinks/add                → Rejected (would increase count)
   {"title": "New Link"}
```

### GET /api/personallinks/get

Retrieves all personal links for the current user.

**Returns:**

200 OK with JSON object containing:

```json
{
  "links": ["Everything", "homenode", "Writeups By Type"],
  "count": 3,
  "total_chars": 42,
  "item_limit": 20,
  "char_limit": 1000,
  "can_add_more": 1
}
```

**Response Keys:**
* **links** - Array of node title strings in display order
* **count** - Number of links in the user's list
* **total_chars** - Total character count across all links
* **item_limit** - Maximum number of items allowed (20)
* **char_limit** - Maximum total character count allowed (1000)
* **can_add_more** - Boolean (1/0) indicating whether the user can add more links (under both limits)

**Error Responses:**

* **401 Unauthorized** - User is not logged in (guest user)

**Example Request:**

```bash
curl https://everything2.com/api/personallinks/get \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Links are stored in the user's `personal_nodelet` VARS as a `<br>` separated string
- Empty and whitespace-only entries are automatically filtered
- Links are node titles, not node IDs, for flexibility
- Enforces dual limits: 20 items OR 1000 total characters (whichever is reached first)

### POST /api/personallinks/update

Replaces all personal links with a new list. This is an atomic operation - the entire list is replaced, not merged.

**Request Body:**

JSON object with:

```json
{
  "links": ["new link 1", "new link 2", "new link 3"]
}
```

**Request Keys:**
* **links** - Array of node title strings (required, must be an array)

**Returns:**

200 OK with the same JSON structure as GET /api/personallinks/get, containing the updated link list.

**Validation:**
* `links` must be an array
* Number of links must not exceed 20 items
* Total character count must not exceed 1000 characters
* Empty strings and whitespace-only strings are automatically filtered out
* Brackets in titles are escaped as HTML entities (`[` → `&#91;`, `]` → `&#93;`)
* HTML members may not use is taken out (`Everything::Markup->clean`)

**Error Responses:**

* **400 Bad Request** - Invalid request data or limit violations
  ```json
  { "error": "Missing links array in request body" }
  { "error": "links must be an array" }
  { "error": "Cannot add more links. You are over the 20 item limit. Please remove items to get back under the limit.",
    "item_limit": 20, "current_count": 25, "new_count": 26 }
  { "error": "Cannot add more characters. You are over the 1000 character limit. Please remove items to get back under the limit.",
    "char_limit": 1000, "current_chars": 1200, "new_chars": 1250 }
  ```

* **401 Unauthorized** - User is not logged in

**Note:** When over limits, the API only rejects updates that would INCREASE usage. Updates that maintain or reduce usage are allowed to help users get back under the limit.

**Example Request:**

```bash
curl -X POST https://everything2.com/api/personallinks/update \
  -H "Cookie: userpass=..." \
  -H "Content-Type: application/json" \
  -d '{"links": ["Everything", "homenode", "Writeups By Type"]}'
```

**Implementation Notes:**

- This completely replaces the existing link list
- To reorder links, send the full list in the new order
- To remove specific links, send the full list without those links
- Bracket escaping prevents link syntax from being interpreted as E2 links
- Updates are stored immediately in the user's VARS
- **Reduction Logic**: If you're over the limit, you can still update as long as the new list has ≤ items and ≤ characters than your current list. This allows users to gradually reduce their usage back under the limit.

### POST /api/personallinks/add

Adds a new link to the end of the user's personal links list. Commonly used to add the current page being viewed.

**Request Body:**

JSON object with:

```json
{
  "title": "Node Title To Add"
}
```

**Request Keys:**
* **title** - The node title to add (required, cannot be empty)

**Returns:**

200 OK with the same JSON structure as GET /api/personallinks/get, containing the updated link list with the new link appended.

**Validation:**
* `title` must be present and non-empty
* User must not be at their link limit (returns error if at limit)
* Brackets in title are escaped as HTML entities
* HTML members may not use is taken out (`Everything::Markup->clean`)

**Error Responses:**

* **400 Bad Request** - Invalid request data or limit reached
  ```json
  { "error": "Missing title in request body" }
  { "error": "Title cannot be empty" }
  { "error": "Cannot add more links. Maximum is 20 items.", "item_limit": 20 }
  { "error": "Cannot add link. Would exceed 1000 character limit.",
    "char_limit": 1000, "current_chars": 950, "new_title_length": 100 }
  ```

* **401 Unauthorized** - User is not logged in

**Example Request:**

```bash
curl -X POST https://everything2.com/api/personallinks/add \
  -H "Cookie: userpass=..." \
  -H "Content-Type: application/json" \
  -d '{"title": "Current Page Title"}'
```

**Implementation Notes:**

- Appends to the end of the existing list
- Does not check for duplicates - users can add the same link multiple times
- Title is the node title as displayed, not a node ID
- Useful for "add current page" functionality in the UI
- **Enforces both limits**: Checks item count (≤20) AND total character count (≤1000) before adding
- If user is already at or over either limit, the add operation is rejected

### DELETE /api/personallinks/delete/:index

Removes a link at the specified index position from the user's personal links list.

**URL Parameters:**
* **index** - The zero-based array index of the link to remove (required, must be numeric and in range)

**Query Parameters:**
* **title** - The link's title (optional). If the link at that index is a different one, because the list changed after the page was loaded, nothing is removed and the answer is `{success: 0, error}`

**Returns:**

200 OK with the same JSON structure as GET /api/personallinks/get, containing the updated link list after deletion.

**Validation:**
* `index` must be numeric (returns 400 if non-numeric)
* `index` must be in range [0, count-1] (returns 400 if out of range)

**Error Responses:**

* **400 Bad Request** - Invalid index
  ```json
  { "error": "Invalid index" }
  { "error": "Index out of range", "count": 5 }
  ```

* **401 Unauthorized** - User is not logged in

**Example Request:**

```bash
curl -X DELETE https://everything2.com/api/personallinks/delete/2 \
  -H "Cookie: userpass=..."
```

**Implementation Notes:**

- Uses zero-based array indexing (first link is index 0)
- Remaining links shift down after deletion
- Updates the user's VARS immediately
- To remove multiple links, call this endpoint multiple times or use `/update` with the desired final list
- **Always allowed**: Delete operations are permitted even when the user is over the limits, since deletion always reduces usage

## Node Vars (Admin)

**Test Coverage: ✅ 100%** (4/4 endpoints tested - t/088_nodevars_api.t)

Current version: *1 (beta)*

Admin-only API for performing CRUD operations on node vars (settings). This API allows administrators to view and modify the key-value settings stored in node vars for any node type that supports them (setting nodes, user nodes, etc.).

**Note:** This API complements the node_parameter API. While node_parameter works with individual node fields, nodevars works with the serialized vars hash stored in the `setting` table.

### GET /api/nodevars/:node_id

Returns all vars (settings) for the specified node.

**URL Parameters:**
* **node_id** - The node_id of the node to retrieve vars from (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "node_id": 123456,
  "node_title": "vote settings",
  "node_type": "setting",
  "vars": [
    { "key": "minvotes", "value": "5" },
    { "key": "votepercent", "value": "0.1" }
  ],
  "vars_count": 2
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **node_id** - The requested node ID
* **node_title** - The title of the node
* **node_type** - The type of the node
* **vars** - Array of key-value objects, sorted alphabetically by key
* **vars_count** - Total number of vars

**Error Responses:**

* **401 Unauthorized** - User is not logged in
* **200 OK with success=0** - Access denied (not admin) or invalid node_id
  ```json
  { "success": 0, "error": "Access denied. Node vars editing is restricted to administrators." }
  { "success": 0, "error": "Invalid node_id" }
  { "success": 0, "error": "Node not found" }
  ```

**Example Request:**

```bash
curl https://everything2.com/api/nodevars/123456 \
  -H "Cookie: userpass=..."
```

### POST /api/nodevars/:node_id/set

Sets a single var value on the specified node.

**URL Parameters:**
* **node_id** - The node_id of the node to modify (required)

**POST Data (JSON):**
* **key** - The var key name (required, must match pattern `^[a-zA-Z0-9_][a-zA-Z0-9_.\-]*$`; dots allow domain keys, e.g. in "known spam domains")
* **value** - The value to set (required for set, omit to delete)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "key": "minvotes",
  "value": "10",
  "action": "set"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **key** - The key that was modified
* **value** - The new value
* **action** - "set" or "deleted"

**Error Responses:**

* **401 Unauthorized** - User is not logged in
* **200 OK with success=0** - Access denied, invalid key format, or node not found
  ```json
  { "success": 0, "error": "Key is required" }
  { "success": 0, "error": "Invalid key format. Use letters, numbers, underscores, dots, and hyphens." }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/nodevars/123456/set \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"key": "minvotes", "value": "10"}'
```

### POST /api/nodevars/:node_id/delete

Deletes a single var from the specified node.

**URL Parameters:**
* **node_id** - The node_id of the node to modify (required)

**POST Data (JSON):**
* **key** - The var key name to delete (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "key": "minvotes",
  "action": "deleted"
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **key** - The key that was deleted
* **action** - Always "deleted"

**Error Responses:**

* **401 Unauthorized** - User is not logged in
* **200 OK with success=0** - Access denied, key not found, or node not found
  ```json
  { "success": 0, "error": "Key 'nonexistent' not found" }
  ```

**Example Request:**

```bash
curl -X POST https://everything2.com/api/nodevars/123456/delete \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"key": "minvotes"}'
```

### POST /api/nodevars/:node_id/bulk

Performs bulk updates and deletes on node vars in a single operation.

**URL Parameters:**
* **node_id** - The node_id of the node to modify (required)

**POST Data (JSON):**
* **set** - Object of key-value pairs to set (optional)
* **delete** - Array of key names to delete (optional)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "updated": ["minvotes", "votepercent"],
  "deleted": ["oldkey"],
  "errors": []
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **updated** - Array of keys that were updated
* **deleted** - Array of keys that were deleted
* **errors** - Array of error messages for any failed operations

**Example Request:**

```bash
curl -X POST https://everything2.com/api/nodevars/123456/bulk \
  -H "Content-Type: application/json" \
  -H "Cookie: userpass=..." \
  -d '{"set": {"minvotes": "10", "maxvotes": "100"}, "delete": ["oldkey"]}'
```

**Implementation Notes:**

- All endpoints require admin permissions (`is_admin`)
- Key validation allows letters, digits, underscores and hyphens (a hyphen can't be the first character)
- Reads and saves with `Everything::Settings`
- Bulk operations validate each key individually; invalid keys are skipped and reported in errors
- The API is used by the Setting and UserEditVars React components

## Categories

Category APIs allow users to manage categories and their membership. Categories can be:
- **Private**: Owned by a specific user or usergroup
- **Public**: Owned by Guest User (any logged-in user can add to them)

All category endpoints except `create` follow the 200 convention: every error, including "not logged in" and permission denials, is HTTP 200 with `{"success": 0, "error": "..."}`. The error lists below are all returned this way.

### GET /api/category/form

What the Create Category form needs: `{success: 1, usergroups, guest_user_id}`. `usergroups` are the ones the caller could make a category for; `guest_user_id` as the maintainer means anyone. A caller who can't create one gets `{success: 1, state}` instead: `needs_level` or `forbidden`.

### POST /api/category/create

Creates a category. Body: `{ "title": "...", "maintainer": <user or usergroup node_id>, "doctext": "..." }`. `maintainer` defaults to the caller and may only be yourself, the public (Guest User) owner, or a usergroup you belong to. If a category with that title already exists, returns `{success: 1, node_id, existing: 1}` without changing it; otherwise `{success: 1, node_id, maintainer}`. Every refusal is HTTP 200 `{success: 0, error}` and makes no category (#4663): a guest, a blank title, no permission to create categories, a caller on Node Forbiddance, a caller below Level 2 who isn't a content editor (the same rule as adding to a category, #4872), or a maintainer the caller may not choose.

### GET /api/category/node_categories?node_id=N

Lists the categories that contain a node: `{success: 1, categories: [{node_id, title, author_user, author_username, is_public, can_remove, prev_node, next_node, position, total}, ...]}` (prev/next are the neighbouring members within that category). Works for guests; `can_remove` is only ever set for logged-in users who may manage the category.

### GET /api/category/list

Returns categories the user can add nodes to, separated into "your categories" (user-owned or usergroup-owned) and "public categories" (and, for editors, `other_categories`). Adding to categories takes Level 2 or a content editor (#4872), so members below Level 2 get an error instead of a list.

**Query Parameters:**
* **node_id** - Optional. If provided, excludes categories that already contain this node

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "your_categories": [
    {
      "node_id": 12345,
      "title": "My Category",
      "author_user": 67890,
      "author_username": "username"
    }
  ],
  "public_categories": [
    {
      "node_id": 23456,
      "title": "Public Category",
      "author_user": 779713,
      "author_username": "Guest User"
    }
  ]
}
```

**Response Keys:**
* **success** - Boolean (1/0) indicating operation succeeded
* **your_categories** - Array of categories owned by the user or their usergroups
* **public_categories** - Array of categories owned by Guest User (public)

**Error Responses:**

* Not logged in
  ```json
  { "success": 0, "error": "Must be logged in" }
  ```
* Below Level 2 and not an editor
  ```json
  { "success": 0, "error": "You need to reach Level 2 to add to categories." }
  ```

### POST /api/category/add_member

Adds a node to a category. The rule (`can_add_to` in `Everything::Node::category`, #4872): signed in, Level 2 or a content editor, and then either an editor (any category), or the category is public (maintained by Guest User), your own, or maintained by a usergroup you're in.

**POST Data (JSON):**
* **category_id** - Node ID of the category (required)
* **node_id** - Node ID of the node to add (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Node added to category",
  "category_title": "Category Name"
}
```

**Error Responses:**

* Not logged in
* Below Level 2 and not an editor
  ```json
  { "success": 0, "error": "You need to reach Level 2 to add to categories." }
  ```
* User cannot add to this category
  ```json
  { "success": 0, "error": "You cannot add to this category" }
  ```
* Node is already in the category
  ```json
  { "success": 0, "error": "Node is already in this category" }
  ```

### POST /api/category/remove_member

Removes a node from a category. For whoever can edit it (see `/api/category/update`).

**POST Data (JSON):**
* **node_id** - Node ID of the category (required)
* **member_id** - Node ID of the member to remove (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Member removed from category"
}
```

**Error Responses:**

* Not logged in
* User cannot manage this category
  ```json
  { "success": 0, "error": "You cannot manage members of this category" }
  ```

### POST /api/category/reorder_members

Reorders members within a category. For whoever can edit it (see `/api/category/update`).

**POST Data (JSON):**
* **node_id** - Node ID of the category (required)
* **member_ids** - Array of member node IDs in desired order (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Member order updated"
}
```

**Error Responses:**

* Not logged in
* User cannot manage this category

### POST /api/category/update

Updates a category's description. Editors can edit every category; otherwise its maintainer, or a member of the usergroup that maintains it. A public category (maintained by Guest User) is edited by editors only, though members can still add to it. Test: [t/309_category_edit_rights.t](../t/309_category_edit_rights.t).

**POST Data (JSON):**
* **node_id** - Node ID of the category (required)
* **doctext** - New description text (can be empty)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Category updated successfully"
}
```

**Error Responses:**

* Not logged in
* User cannot edit this category

### POST /api/category/update_meta

Updates a category's title and/or owner. **Editors only.**

**POST Data (JSON):**
* **node_id** - Node ID of the category (required)
* **title** - New title (optional)
* **author_user** - New owner's node ID (optional)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "message": "Category settings updated"
}
```

**Error Responses:**

* Not logged in
* Only editors can change category settings
* A category with that title already exists

### GET /api/category/lookup_owner

Looks up a user or usergroup by name for the owner field. **Editors only.**

**Query Parameters:**
* **name** - Username or usergroup name to look up (required)

**Returns:**

200 OK with JSON object containing:

```json
{
  "success": 1,
  "found": 1,
  "node_id": 12345,
  "title": "username",
  "type": "user"
}
```

Or if not found:

```json
{
  "success": 1,
  "found": 0
}
```

**Error Responses:**

* Not logged in
* Only editors can lookup owners

## Custom Style

### GET /api/customstyle

The caller's custom styles, for the Style Defacer: `{success: 1, customstyle}`. Members only. Save them with `POST /api/preferences/set`.

### GET /api/customstyle/popular

**Test Coverage: ✅** (t/482_data_pages_three.t)

The default stylesheet, then the ones chosen by members seen in the last six months, most used first, and the caller's own: `{ stylesheets: [{node_id, title, author, user_count | is_default}], current_style, has_custom_style }`. Open to guests.

### POST /api/customstyle/clear

**Test Coverage: ✅** (t/173_customstyle_api.t)

Clears the calling user's custom CSS (the `customstyle` VAR set via the Style Defacer). Replaces the legacy `?clearVandalism` GET that mutated VARS during render on The Catwalk / Theme Nirvana (#4401). Login required; acts on the authenticated user (no request body needed).

**Response (200 OK):**

Success:
```json
{ "success": 1, "message": "Your custom theme has been cleared." }
```

Error - guest:
```json
{ "success": 0, "error": "Login required" }
```

## Feed EDB

### GET /api/feed_edb

Admins. How many times the caller has been borged: `{ current_count }`.

### POST /api/feed_edb/borg

**Test Coverage: ✅** (t/171_feed_edb_api.t)

**Admin-only.** The "simulate being borged by EDB" toy — sets the calling admin's `numborged`/`borged` VARS and flips their `room.borgd`. Replaces the legacy `?numborgings=` GET that mutated state during render (#4390).

**Request body (JSON):**
```json
{ "numborgings": 3 }
```

**Response (200 OK):**

Success (`current_count` is the resulting borg count):
```json
{ "success": 1, "current_count": 3, "message": "..." }
```

Errors: `{ "success": 0, "error": "Login required" }` (guest), `"Admins only"` (non-admin), `"numborgings must be an integer"` (bad input).

## Oracle (Admin)

### POST /api/oracle/setvar

**Test Coverage: ✅** (t/174_oracle_api.t)

**Admin-only.** Sets a single VAR on an arbitrary user — the Oracle's raw var editor. Replaces the render-time save on another user that ran off query params in The Oracle's page (#4405). Read-modify-write (only the named key changes); the write is `devLog`-audited.

**Request body (JSON):**
```json
{ "user": "SomeUser", "var": "easter_eggs", "value": "9" }
```

**Response (200 OK):**

Success:
```json
{ "success": 1, "user": "SomeUser", "var": "easter_eggs", "value": "9" }
```

Errors: `{ "success": 0, "error": "Admin access required" }`, `"A user and a variable name are required"`, `"User not found: <user>"`.

### GET /api/oracle/vars and /api/oracle/var

**Test Coverage: ✅** (t/330_url_param_pages.t)

`/api/oracle/vars?user=<name>` lists a member's vars: `{ success, username, user_id, vars: [{ key, value, ... }] }`. **Editors** get only `easter_eggs`, `nodelets`, `userstyle`, `wuhead` and `browser`; **admins** get everything but the notelet. Vars that hold node ids come with the nodes' titles. `&classic=1` (The Oracle Classic, admins only) gives the raw values.

`/api/oracle/var?user=<name>&var=<key>` (admins only) gives one: `{ success, username, var_name, value }`.

## Node Forbiddance (Admin)

Forbids / unforbids a user from creating nodes (the `nodelock` table). Replaces the render-time mutations in the Node Forbiddance page — a POST `forbid` form and a GET `?unforbid=` link that wrote `nodelock` on load (#4408). All of these are **admin-only**.

### GET /api/nodeforbiddance

**Test Coverage: ✅** ([t/480_data_pages.t](../t/480_data_pages.t))

Who is forbidden: `{success: 1, forbidden_users: [{user_id, user_title, forbidder_id, forbidder_title, reason}]}`. `reason` is HTML, with its `[links]` made.

### POST /api/nodeforbiddance/forbid

**Test Coverage: ✅** (t/175_nodeforbiddance_api.t)

Locks a user out of node creation. Idempotent (won't stack duplicate `nodelock` rows). `devLog`-audited.

**Request body (JSON):**
```json
{ "user": "BadUser", "reason": "spamming" }
```

**Response (200 OK):**

Success:
```json
{ "success": 1, "message": "It is done...they have been forbidden", "user": "BadUser" }
```

Errors: `{ "success": 0, "error": "Admin access required" }`, `"A username is required"`, `"User not found: <user>"`.

### POST /api/nodeforbiddance/unforbid

**Test Coverage: ✅** (t/175_nodeforbiddance_api.t)

Releases a node-creation lock.

**Request body (JSON):**
```json
{ "user_id": 12345 }
```

**Response (200 OK):**

Success:
```json
{ "success": 1, "message": "It is done...they are free" }
```

Errors: `{ "success": 0, "error": "Admin access required" }`, `"A numeric user_id is required"`.

## Mark Discussions Read

Marks all CE / admin debates as read for the calling user (advances `lastreaddebate`). Replaces the render-time `lastreaddebate` writes in `Everything::Page::mark_all_discussions_as_read` (the GET `?mark_ce_read` / `?mark_admin_read` links) (#4410). Both endpoints take no request body.

### POST /api/markdiscussionsread/ce

**Test Coverage: ✅** (t/176_markdiscussions_api.t)

Marks all **Content Editors** debates read. **Editor or admin** only.

**Response (200 OK):**
```json
{ "success": 1, "count": 12, "message": "All CE debates have been marked as read (12 debates updated)." }
```

Error - not editor/admin: `{ "success": 0, "error": "Editor or admin access required" }`.

### POST /api/markdiscussionsread/admin

**Test Coverage: ✅** (t/176_markdiscussions_api.t)

Marks all **admin (gods)** debates read. **Admin** only. Same response shape as `/ce` (the `message` references admin debates).

Error - not admin: `{ "success": 0, "error": "Admin access required" }`.

## Random Node

### GET /api/randomnode

Returns a random content node from the `randomnodes` DataStash (the same set the Random Nodes nodelet uses, so no live query). Falls back to a fresh live pick when the stash is empty. Replaces the legacy `op=randomnode` redirect (#4335).

**Response (200 OK):**
```json
{ "success": 1, "node_id": 1234567, "title": "Some Node" }
```

(The live-pick fallback returns only `node_id`.)

Error: `{ "success": 0, "error": "No random node available" }`.

## Bounties

The "Everything's Most Wanted" bounty board — a user stakes GP on getting a node/nodeshell filled, and sheriffs/admins moderate. Posting requires user level ≥ a minimum, **or** sheriff/admin. Most actions operate on the *caller's own* bounty; `yank` is sheriff/admin-only.

### GET /api/bounties

Read model for the bounty board.

**Response (200 OK):**
```json
{
  "success": 1,
  "user_level": 5, "min_level": 3,
  "is_sheriff": 0, "is_admin": 0,
  "user_gp": 800, "bounty_limit": 80,
  "has_bounty": 0, "current_bounty": null,
  "gp_optout": 0,
  "bounties": [],
  "justice_served": [],
  "can_post": 1
}
```

### POST /api/bounties

Post a new bounty (the caller becomes the "sheriff"). Requires posting rights. The reward is staked from the caller's GP up front and cannot exceed 10% of their total GP. Members who have opted out of GP can only post a 0 GP bounty.

**Request body (JSON):**
```json
{ "outlaw": "Node To Be Filled", "reward": 50, "comment": "optional note" }
```

**Response (200 OK):** `{ "success": 1, "message": "Your bounty has been posted!" }`.
Errors (`{ "success": 0, "error": "..." }`): missing/invalid outlaw node, reward exceeds 10% of GP, etc.

### POST /api/bounties/remove

Remove the caller's own bounty; any staked GP is refunded, even if they have since opted out of GP. Requires posting rights.

### POST /api/bounties/reward

Pay out the bounty's staked GP to a winner and close it. Requires posting rights.

**Request body (JSON):** `{ "winner": "Username" }` (cannot be yourself, or a member who has opted out of GP).

### POST /api/bounties/award

Like `reward`, but also grants a custom (non-GP) prize and records it in the "justice served" log.

**Request body (JSON):** `{ "winner": "Username", "prize": "a custom prize" }`.

### POST /api/bounties/yank

Remove **another** user's bounty (refunding their staked GP). **Sheriffs or admins only.**

**Request body (JSON):** `{ "removee": "Username" }`.

## Searches

### GET /api/node_search?q=TERM&scope=SCOPE&limit=N

Title-prefix search used by the site's autocomplete widgets. `q` is required (200 `{success: 0}` without it). `scope` (default `users`) is one of `users`, `usergroups`, `users_and_groups`, `group_addable` (needs `group_id`; excludes current members), `nodegroup_addable` (needs `group_id`; admins only), `message_recipients` (users who aren't blocking you, usergroups you may message, and forward aliases such as `c_e`), `e2nodes`, `all_nodes` (admins only), and `all` (the search box: titles with every word, wherever it is in the title, or with any of them if there are none; the title itself first, then the same but for "The", "A" or "An", and ones that start with it. Some node types are only included for admins/developers). Returns `{success: 1, results: [...], count, scope}`.

### GET /api/user_search?username=NAME

A user's writeup list (the "writeups by user" view). Params: `page` (default 1), `per_page` (default 50), `orderby` (one of `publishtime_desc|asc`, `title_asc|desc`, `reputation_desc|asc`, `type_asc|desc`, `hits_desc|asc`, `cools_desc|asc`, `random`; unknown values, and the reputation orders on another member's list unless you're an editor, fall back to newest first), `filter_hidden`. Returns `{username, user_id, writeups, total, page, per_page, total_pages, orderby, can_see_rep, is_self, is_editor}`; reputation is only included for yourself, editors, and writeups you have voted on. A missing username is 400 (older-style error); an unknown user returns 200 with `error: "User not found"` and an empty list.

### GET /api/drafts/search

See **Drafts**.

## Account & Signup

### POST /api/signup

Creates an account. Body: `{ "username", "password", "email", "recaptcha_token" }` (reCAPTCHA is enforced in production). Success: `{success: true, username, linkvalid}` (days the emailed activation link stays valid); the account is activated through `POST /api/users/confirm`. Failures are 200 with `{success: 0, error: <code>}`, e.g. `invalid_username` (with `problem` and `message`, as `GET /api/user/available`), `username_taken`, `invalid_password`, `invalid_email` (malformed, or over 254 characters; `message` says which, #4914), `recaptcha_missing`/`recaptcha_failed`/`recaptcha_score`, `creation_failed`, plus anti-abuse refusals; an unparseable body is 400 `invalid_json`. Any other method/path under `/api/signup` returns 404.

### POST /api/password/reset-request

Starts a password reset. Body: `{ "who": "<username or email>", "password": "...", "passwordConfirm": "..." }` (new password, at least 6 characters). Emails a confirmation link; the reset is completed through `POST /api/users/confirm` with `action: "reset"`. An account is sent one link every five minutes. Returns `{success: 1, message}` or `{success: 0, error}`.

## E2node Editor Tools

`/api/e2node/:id/...` — **editors only** (except `GET :id/writeups`): anyone else gets a 401. Other errors are 200 with `{success: 0, error}` (`E2node not found`, …).

| Endpoint | Body / notes |
|---|---|
| `POST /api/e2node/:id/firmlink` | `{ to_node: "<title>", note_text? }` — firmlink this e2node to another node. `note_text` (at most 1024 characters) is shown after the link under "See also" |
| `PUT /api/e2node/:id/firmlink/:target` | `{ note_text }` — change the note on the firmlink to node `:target`; an empty one removes the note and keeps the link. Answers with `firmlinks`, as the other two do |
| `DELETE /api/e2node/:id/firmlink/:target` | Remove the firmlink to node `:target` |
| `POST /api/e2node/:id/repair` | `{ no_reorder? }` — repair the node (and re-sort its writeups unless `no_reorder`) |
| `POST /api/e2node/:id/orderlock` | `{ unlock? }` — lock or unlock writeup order |
| `POST /api/e2node/:id/title` | `{ new_title }` — retitle; fails if an e2node with that title exists |
| `GET`/`POST /api/e2node/:id/lock` | GET (or POST without `action`) returns lock status; POST `{ action: "lock", reason }` or `{ action: "unlock" }` |
| `POST /api/e2node/:id/reorder` | `{ writeup_ids: [...] }` (must list every writeup in the node), optionally `lock_order`; or `{ reset_to_default: 1 }`: ledes, then by publish time, then Webster 1913. A changed order is written to the security log ("Writeup reorderings"), as it is when a repair or a writeup moved in changes it. Answers with the order saved, `writeup_ids` |
| `GET`/`POST /api/e2node/:id/softlinks` | GET (or POST without `delete_ids`) lists softlinks; POST `{ delete_ids: [...] }` removes them |
| `GET /api/e2node/:id/writeups` | **Anyone who can read the e2node** (not editor-only). `{ success: 1, group: [...] }`: every writeup, including the ones the viewer's settings (Pit of Abomination, `repThreshold`) leave out of the page payload, which sends only `hidden_count`. Used by the "N writeups hidden. show" line and the reorder panel |

## Writeup Moderation & Admin Node Editing

`/api/admin/...`. Guests get 401. These endpoints still use 4xx statuses with a JSON `error` for most failures; `remove_writeups` and `users/cleanup` follow the 200 convention.

| Endpoint | Access | Body / notes |
|---|---|---|
| `GET /api/admin/node/:id` | admins | Node fields for the admin edit form (editable types only) |
| `POST /api/admin/node/:id/edit` | admins | `{ title?, maintainedby_user? }`; 409 on a duplicate title |
| `GET`/`POST /api/admin/node/:id/basicedit` | admins | GET returns the raw node fields; POST `{ fields: { name: value } }` writes them. Login details aren't among them |
| `POST /api/admin/writeup/:id/insure` | editors | Toggles insurance on a writeup. Insuring records the insuring editor in the `publish` table (the insurance ledger behind Your Insured Writeups and `insured_by`); uninsuring removes the row |
| `POST /api/admin/writeup/:id/remove` | the author, or editors | `{ reason }` (required when an editor removes someone else's writeup). Returns the writeup to draft status (`private` for the author's own removal, `removed` for an editorial one), records a node note and raises the "author/editor removed writeup" notification for the editors who follow removals. An editor can't remove someone else's insured writeup (`{success: 0, error: "Writeup is insured"}`); a writeup in a maintenance node costs its author no XP |
| `GET /api/admin/writeups_by?author=&page=` | editors | An author's writeups by title, 100 a page: `{ author, writeups: [{node_id, title}], total, page, per_page, total_pages }` |
| `POST /api/admin/remove_writeups` | editors | Bulk editorial removal: `{ writeup_ids: [...], reason }` or `{ author_id, reason }` (all of that author's writeups). Skips insured writeups; notifies authors unless they've opted out |
| `POST /api/admin/writeup/:id/remove_vote` | admins | Takes back the caller's own vote on the writeup: its totals, the author's XP from an upvote, and the vote returned to spend again |
| `POST /api/admin/writeup/:id/remove_cool` | admins | Removes the caller's own C! from the writeup |
| `POST /api/admin/user/:id/lock` / `unlock` | admins | Lock or unlock an account; returns `{success, message, user}` |
| `POST /api/admin/users/cleanup` | admins | Mass account review: `{ usernames: [...] or "newline\nseparated", smite? }`. Deletes accounts that are safe to delete (never logged in, no content), locks the rest, and skips staff and the guest account; returns per-user `results` and `saved_users` |

Related editor tools:

| Endpoint | Access | Body / notes |
|---|---|---|
| `GET /api/writeup_reparent?old_e2node_id=&old_writeup_id=&new_e2node_id=` | editors | Resolves source/destination info for the reparent tool |
| `POST /api/writeup_reparent/reparent` | editors | `{ new_e2node_id, writeup_ids: [...] }` — move writeups to another e2node; per-writeup results. The destination is then put in order (lede first, the rest by date) unless its order is locked |
| `GET /api/nodeshells?username=` | logged-in | The nodeshells a member created, your own unless named: `{ for_user, nodeshells, state }`. With `state: "no_such_user"` the list is your own |
| `GET /api/nodeshells/filled` | logged-in | The nodeshells you created that others have written in and you haven't: `{ nodeshells: [{node_id, title}] }` |
| `GET /api/nodeshells/random` | logged-in | 1200 (`num_searched`) node ids picked at random, and those that are nodeshells with no firmlinks: `{ num_searched, nodeshells }` |
| `GET /api/nodeshells/recent` | anyone | The newest 50 nodeshells made in the last week, up to yesterday: `{ nodeshells: [{node_id, title, createtime}] }` |
| `POST /api/nodeshells/delete` | editors | `{ nodeshells: ["title", ...] }` — delete empty e2nodes; per-title results |
| `GET /api/userimages` | admins | The 20 newest homenode images waiting for approval: `{ images: [{userId, userName, imageUrl}] }` |
| `POST /api/userimages/approve` / `delete` | editors | `{ userId }` — approve or clear a pending homenode image |
| `GET /api/list_nodes/types` | editors, developers | `{ node_types, default_type }`: the types the caller may list, and the one they picked last (0 for none) |
| `GET /api/list_nodes/list?type_id=&sort1=&sort2=&filter_user=&filter_user_not=&offset=` | editors, developers | Paged node listing by type (page size grows with role). Only the types `/types` offers the caller (`hidden_types`); for debates, discussion comments and collaborations, only the nodes the user can read, and `total` counts only those |

## Chatter

All chatter endpoints require login (401 for guests).

| Endpoint | Notes |
|---|---|
| `GET /api/chatter?limit=&offset=&room=&since=` | Recent chatterbox lines (a JSON array). Asking for a room you can't enter returns `[]`. In the Halloween period a sender wearing a costume has `author_user.costume` set: show it in place of `author_user.title`, still linking to the user (#4673) |
| `POST /api/chatter/create` | `{ message }`; slash-commands are processed server-side. Returns `{success: 1, chatter}` or `{success: 0, error}`; an empty message is 400. A borged or chat-suspended member can still use `/msg`, `/tell`, `/invite`, `/ignore`, `/unignore`, `/help`, `/chatteroff`, `/chatteron` and `/macro`; anything that posts to the room gets `{success: 0, error}` saying why (#4834). So does a repeat of what they last said within eight minutes, and a command with nothing after it gets how it is used (#5107). `/chatteroff` and `/chatteron` also return `public_chatter_off` (1/0) so the chatterbox can switch state without a reload |
| `POST /api/chatter/clear` | `{ scope: "room" }` (default; **chanops**) or `{ scope: "all" }` (**admins**). Returns `{success: 1, deleted, scope}`; denial is 403 `{error}` |
| `POST /api/chatter/clear_all` | Same as `clear` with `scope: "all"` (admins) |

The Other Users nodelet data lives at `GET /api/chatroom` (see **Chatroom**); mass-moving users between rooms is `POST /api/bouncer` (chanops; `{ usernames: [...], room_title }`), and the rooms to choose from are `GET /api/bouncer/rooms` (chanops).

## Notifications

Logged-in users only (401 for guests).

* **GET /api/notifications** — `{ notifications: [...], showSettings }`, the rendered notifications the user can see (same structure as the nodelet's initial render). `showSettings` is 1 until they've chosen which notifications they want.
* **POST /api/notifications/dismiss** — `{ notified_id }`. Returns `{success: 1, notified_id, notifications}`. Older-style errors: 400 for a bad id, 404 not found, 403 for someone else's notification.

Notification subscriptions are saved via `POST /api/preferences/notifications`.

## User Interactions

**Test Coverage: ✅** ([t/080_userinteractions_api.t](../t/080_userinteractions_api.t))

The unified per-user block list: `hide_writeups` (hide their writeups from New Writeups etc.) and `block_messages` (ignore their messages). Logged-in users only (401 for guests); errors are 200 with `{success: 0, error}`.

| Endpoint | Notes |
|---|---|
| `GET /api/userinteractions` | All of the caller's entries |
| `GET /api/userinteractions/:id` | Entry for one user/usergroup id |
| `POST /api/userinteractions/create` | `{ username or node_id, hide_writeups, block_messages }` → `{success: 1, node_id, title, type, hide_writeups, block_messages}` |
| `POST /api/userinteractions/:id/action/update` | `{ hide_writeups, block_messages }` |
| `DELETE /api/userinteractions/:id/action/delete` | Removes the entry |

## Nodelets & Personal Tools

All require login (guests get 401 or `{success: 0, error}`).

| Endpoint | Notes |
|---|---|
| `GET /api/nodelets` | `{success: true, nodelets: [{node_id, title}, ...]}` — the caller's nodelet order |
| `POST /api/nodelets` | `{ nodelet_ids: [...] }` — save a new order; ids that aren't nodelets are left out; 4xx `{success: 0, error}` for bad ids |
| `GET /api/notelet` | The caller's notelet as the editor shows it: `{ notelet_raw, notelet_screened, char_count, max_length, user_level, notelet_enabled, keep_comments }` (empty for a guest) |
| `POST /api/notelet/save` | `{ notelet_source, keep_comments? }` — save the Notelet nodelet source |
| `POST /api/notelet/castrate` | Comment out all JavaScript in the caller's notelet |
| `GET /api/weblogmenu` | The weblogs the caller may post to: `{ weblogs: [{node_id, staticTitle, dynamicTitle, hidden}], nameifyWeblogs }` |
| `POST /api/weblogmenu/update` | `{ nameifyWeblogs?, weblogs?: { "<group id>": 0/1 } }` — Usergroup Weblog menu settings |
| `GET /api/node_tracker` | The caller's writing stats, and what changed since they last updated. Saves nothing |
| `POST /api/node_tracker/update` | Saves the caller's current writing stats as the new Node Tracker baseline; returns the refreshed tracker payload |
| `GET /api/nodebackup` | `{ available }`: whether backups can be made here (not in development). Members only |
| `POST /api/nodebackup/create` | `{ contentType: "writeups"|"drafts"|"both", format: "raw"|"html"|"both" }` — builds a zip of your content and returns `{success: 1, downloadUrl, filename, nodeCount}` (admins may pass `forNoder`). Not available in development |
| `GET /api/xp/recalculated` | **Editors.** Everyone who has used Recalculate XP: `{ users: [{node_id, title, level, xp}] }` |
| `GET`/`POST /api/xp/stats` | Caller's XP breakdown, with `ineligibleState` (`joined_later`, `already_done` or empty) beside the reason they can't recalculate (admins may POST `{ username }`; for anyone else it's ignored) |
| `POST /api/xp/recalculate` | `{ confirmed: 1 }` — one-time XP recalculation for eligible users (admins may pass `username`; for anyone else it's ignored) |
| `POST /api/customstyle/clear` | See **Custom Style** |

## Weblogs

| Endpoint | Access | Notes |
|---|---|---|
| `GET /api/weblog/available` | anyone (guests get an empty list) | `{success: 1, groups}` — usergroups the caller can post to |
| `GET /api/weblog/:id?limit=5&offset=0` | anyone | Entries in a weblog; `can_remove` reflects the caller |
| `POST /api/weblog/:id` | members of the usergroup | `{ to_node }` — post a document-type node to the group's weblog |
| `DELETE /api/weblog/:id/:to_node` | admins, the group owner, or whoever linked the entry | Remove an entry |
| `GET /api/usergrouppicks` | logged-in (gods and Content Editors lists: editors) | `view_weblog`: a group's id. The groups with a weblog, and that one's entries |
| `POST /api/usergrouppicks/unlink` | admins | `{ weblog_id, node_id }` |

## Collaborations, Discussions & Registries

The collaboration and discussion endpoints answer guests with an older-style 401.

| Endpoint | Access | Notes |
|---|---|---|
| `POST /api/collaborations/:id/action/save` | the collaboration's members, CRT leads, editors, admins | `{ doctext?, public? }`; refused while another user holds the edit lock |
| `POST /api/collaborations/:id/action/lock` | those who can edit it now: its members unless someone else has the lock, editors, admins | Take the edit lock, which the edit form does as it opens. Returns `{ success, doctext, public }`: the text as it is now |
| `POST /api/collaborations/:id/action/unlock` | the lock holder, editors, admins | Release the edit lock |
| `POST /api/collaborations/:id/action/addmember` | editors, admins | `{ name }` (user or usergroup) |
| `POST /api/collaborations/:id/action/removemember` | editors, admins | `{ node_id }` |
| `POST /api/collaborations/:id/action/delete` | users with delete permission on the node | Deletes the collaboration (unless it's marked undeletable); denial is 403 |
| `POST /api/debatecomments/action/create` | members of the chosen usergroup, admins | `{ title, doctext, restricted: <usergroup id>, announce? }` — start a usergroup discussion; `announce` has Virgil message the group (gods → e2gods) |
| `POST /api/debatecomments/:id/action/read` | users who can see the discussion | Marks the discussion it's in as read, which its first page does as it opens |
| `POST /api/debatecomments/:id/action/reply` | users who can see the discussion | `{ title, doctext }` — Virgil messages the author of the comment replied to, unless it's the replier or they set `no_discussionreplynotify` |
| `POST /api/debatecomments/:id/action/save` | the comment's author, admins | `{ title?, doctext? }` |
| `POST /api/debatecomments/:id/action/delete` | admins | Deletes the comment and its replies |
| `GET /api/create_a_registry` | logged-in | `{can_create, current_level}` — registries need level 8 |
| `POST /api/create_a_registry/create` | level 8+ | `{ title, description, input_style }` |
| `GET /api/registrations/:id/entries` | logged-in | Entries in a registry |
| `POST /api/registrations/:id/action/submit` | logged-in | `{ data (≤255), comments? (≤512), in_user_profile? }` — add or update your entry |
| `POST /api/registrations/:id/action/delete` | logged-in | Delete your own entry |
| `POST /api/registrations/:id/action/admin_delete` | admins | `{ user_id }` — delete someone's entry |
| `POST /api/registrations/:id/action/update` | creator, admins | `{ title? (≤240), doctext? }` — change the registry's title and introduction. Returns `{success: 1, message, registry: {node_id, title, doctext}}`. Test: [t/310_registry_edit.t](../t/310_registry_edit.t) |

All of these use the 200 convention except that guests get 401 and the collaboration-delete denial is 403.

## More Polls

| Endpoint | Access | Notes |
|---|---|---|
| `POST /api/poll_creator/create` | logged-in | `{ title (≤64), question (≤255), options: [≥2 strings ≤255] }` |
| `GET /api/polls/list?status=&startat=&limit=8` | anyone | Paged poll directory (`limit` at most 100) |
| `POST /api/polls/set_current` | admins | `{ poll_id }` — make a poll the current one |
| `POST /api/polls/delete` | admins | `{ poll_id }` |

## GP, Gifts & Fun

All require login and follow the 200 convention.

| Endpoint | Notes |
|---|---|
| `GET /api/sanctify/status` | Eligibility to sanctify (level 11+, or editors) |
| `POST /api/sanctify/give` | `{ recipient, anonymous? }` — gift 10 GP and a point of sanctity; notifies via Cool Man Eddie. Neither member may have opted out of GP. Same rules as the chatterbox `/sanctify` (both use the user class's `sanctify`) |
| `GET /api/e2_penny_jar` | How many pennies are in the jar: `{ pennies_in_jar }` |
| `POST /api/e2_penny_jar/give` / `take` | Add a penny to, or take one from, the community GP jar |
| `GET /api/costumes/shop` | Whether the shop is open, what a costume costs the caller, and what they wear: `{ isHalloween, costumeCost, currentCostume, hasCostume, canAfford }` |
| `POST /api/costumes/buy` | `{ costume }` (≤40 chars, not an existing username) — Halloween only; 30 GP (free for admins), not for members who have opted out of GP |
| `POST /api/costumes/remove` | **Editors.** `{ username }` — strip someone's costume |

See also **Gift Shop** and **Wheel of Surprise** above.

## Achievements

### GET /api/achievements

The signed-in member's achievements, in the shape below without `awarded`. Checks and awards nothing. Guests get `{success: 0, error}`.

### POST /api/achievements/check

Checks every achievement for the signed-in member and awards any they now qualify for (with the usual achievement notification, if they've turned it on). Returns `{success: 1, awarded: [ids newly earned], achieved: [...], unachieved: [...], achieved_count, total_count}`, where each achievement is `{id, display, type, subtype}`; `achieved` includes retired achievements the member earned, `unachieved` only those still available. The My Achievements page calls this when it opens. Guests get `{success: 0, error}`, and so does any method other than POST.

Achievements are also checked after a vote (the voter's vote achievements, the author's reputation and experience ones), a C! (both members' cool achievements, the author's experience), publishing (writeup and experience), karma from a bless, Wheel of Surprise spins and Gift Shop token and egg purchases (miscellaneous), and joining a usergroup through `POST /api/usergroups/:id/action/adduser`. The `achievements` cron job checks every member seen in the last two days, once a day. The rules are in `Everything::Achievements`.

## Staff Tools

Unless noted, these follow the 200 convention.

| Endpoint | Access | Body / notes |
|---|---|---|
| `GET /api/suspension/user/:username` | chanops, editors, admins | A user's suspensions plus the types the caller may manage (chanops: chat/room/topic only) |
| `POST /api/suspension/suspend` / `unsuspend` | chanops, editors, admins | `{ username, sustype_id }`, where `sustype_id` is a `sustype` node; lifting a suspension the user doesn't have is 200 `{success: 0, error: "Not suspended"}` (other errors are older-style 4xx) |
| `POST /api/spamcannon` | editors | `{ recipients: [...] (≤20), message }` — send one message to several users |
| `POST /api/superbless/grant_gp` | editors | `{ users: [{ username, amount }] }`. A member who has opted out of GP gets a per-user error |
| `POST /api/superbless/grant_xp` / `grant_cools` / `fiery_hug` | admins | Same body shape (older-style 4xx errors) |
| `POST /api/teddybear/hug` | admins | `{ users: [...] }` or `{ usernames: [...] }` (older-style 4xx errors) |
| `POST /api/easter_eggs/bestow` | admins | `{ users: [{ username, amount? }] }` or `{ usernames: [...] }` (older-style 4xx errors) |
| `GET /api/websterbless` | editors, admins | `{ webster_id, msg_count }` |
| `POST /api/websterbless/bless` | editors, admins | `{ blessings: [...] }`, up to 10 — thank users for Webster 1913 corrections (PM, karma, GP); not yourself |
| `POST /api/the_tokenator/tokenate` | admins | `{ users: [...] }` — give chatterbox-topic tokens |
| `GET /api/borgclinic?clinic_user=` · `POST /api/borgclinic/setborg` | admins | The member's borg count (`{ user, user_id, borg_count }`); `{ user, count }` |
| `POST /api/nate_s_secret_unborg_doc/unborg` | admins | Unborg yourself |
| `GET /api/ip_blacklist/list?offset=` · `POST /api/ip_blacklist/add` / `remove` | admins | add `{ ips: "one per line", reason }`; remove `{ id }`. Each returns the refreshed list page |
| `POST /api/nodetype_changer/lookup` / `change` | admins | `{ node_id }`; `{ change_id, new_nodetype, confirmed? }` (core types need `confirmed`) |
| `GET /api/renunciation?wu_id=` · `POST /api/renunciation/transfer` / `nodes` | editors, admins | A writeup's author and e2node (`{ user, node }`), to fill the form in; `{ user_from, user_to, namelist }`; `{ user }` |
| `POST /api/resurrect/node` | admins | `{ node_id, source: "tomb"|"heaven" }` — restore a deleted node. Returns `{ success, message, node_id, title, source, e2nodeAttached, passwordResetNeeded }`; a resurrected account has no usable password (`passwordResetNeeded`) until its owner resets it. A copy whose type no longer exists or is retired (NodeBase `%RETIRED_NODETYPES`), or that can't be read back, is refused with `success: 0` and the reason in `error` (`$DB->resurrect_refusal`) |
| `GET /api/node_parameter?node_id=` · `POST /api/node_parameter/set` / `delete` | admins | `{ node_id, param_name, param_value }` / `{ node_id, param_name }` |
| `POST /api/nodegroups/:id/action/addnode` / `removenode` | admins | `{ node_ids: [...] }` |
| `POST /api/nodegroups/:id/action/reorder` | admins | JSON array of member ids |
| `GET /api/usergroup_message_archive_manager` · `POST /api/usergroup_message_archive_manager/apply` | admins | Every usergroup and whether it archives (`{ usergroups: [{group_id, group_title, is_archiving}], num_archiving, num_not_archiving, archive_node_id }`); `{ changes: [{ group_id, action: "1" (disable) / "2" (enable) }] }` |
| `GET /api/sqlprompt` | site operators only | `{ formatStyle }`: how they last chose to see results |
| `POST /api/sqlprompt/query` | site operators only | `{ query, hide_results? }` — the SQL console |

(The Oracle, Node Forbiddance, Node Vars, Feed EDB and Mark Discussions Read tools have their own sections.)

## Page Read Models

**Test Coverage: ✅** for those of the pages that loaded their data on the server until 2026-12-26 ([t/480_data_pages.t](../t/480_data_pages.t)), those the last 14 address-reading pages use ([t/430_last_param_pages.t](../t/430_last_param_pages.t): each page and its API allow the same people), and those of #4789 ([t/330_url_param_pages.t](../t/330_url_param_pages.t)).

Many documents are now "pure" pages: the server-side page only gates access and the React component fetches its data from a `GET` endpoint that reads its options from the URL. All are 200-convention; a gate failure returns `{success: 0, state: "guest"|"admin"|"staff"|"permission"}` (React supplies the wording), or `{success: 0, error}` for older ones.

| Endpoint | Access | Query params |
|---|---|---|
| `/api/a_year_ago_today` | anyone | `yearsago` (1), `startat` |
| `/api/admin/users/gp_optouts`, `/api/admin/users/infravision` | admins | — |
| `/api/alphabetizer` | anyone | — |
| `/api/bad_spellings_listing` | anyone | — |
| `/api/blind_voting_booth` | members | — |
| `/api/chatterbox_help_topics` | anyone | — |
| `/api/edev_faq` | anyone | — |
| `/api/ipfrom` | anyone | — |
| `/api/server_telemetry` | editors | — |
| `/api/settings` | members (Admin tab settings: editors) | — |
| `/api/your_gravatar` | members | — |
| `/api/betweenthecracks/search` | logged-in | `max_votes` (5), `min_rep` |
| `/api/cache_dump` | admins | — |
| `/api/caja_de_arena` | admins | `gonesince`, `showlength`, `published`, `extlinks`, `page` |
| `/api/clientdev_home` | clientdev members, admins | `nextweblog` |
| `/api/clientdev_home/clients` | anyone | — |
| `/api/content_reports`, `/api/content_reports/:driver` | editors | — |
| `/api/cool_archive` | anyone | `orderby`, `useraction`, `cooluser`, `limit`, `offset` |
| `/api/database_lag_o_meter` | anyone | — |
| `/api/display_categories` | anyone | `p` (page, from 0), `m` (maintainer), `o` (`m`: by maintainer) |
| `/api/drafts_for_review` | logged-in (note counts: editors) | — |
| `/api/e2_sperm_counter`, `/api/e2_staff` | anyone | — |
| `/api/edev_documentation_index` | anyone (`is_developer` flag) | — |
| `/api/editor_endorsements` | anyone | `editor` (user id) |
| `/api/everything_data_pages` | anyone | — |
| `/api/everything_document_directory` | logged-in (types shown depend on role) | `filter_nodetype`, `filter_user`, `edd_limit` |
| `/api/everything_finger` | anyone (hidden members: infravision; how new: editors) | — |
| `/api/everything_i_ching` | anyone (a new cast each time) | — |
| `/api/everything_publication_directory` | thepub members, admins | — |
| `/api/everything_s_best_users` | anyone | `ebu_showdevotion`, `ebu_showaddiction`, `ebu_newusers`, `ebu_showrecent` |
| `/api/everything_s_best_writeups` | editors | — |
| `/api/everything_s_biggest_stars` | anyone | — |
| `/api/everything_s_richest_noders` | admins | — |
| `/api/everything_statistics` | admins | — |
| `/api/homenode_inspector` | editors | `gonetime`, `goneunit`, `maxwus`, `showlength`, `extlinks`, `dotstoo`, `page` |
| `/api/ip_hunter` | admins | `hunt_name` or `hunt_ip` |
| `/api/level_distribution` | anyone | — |
| `/api/levels/get_levels` | anyone | `first_level` (0), `second_level` (12): whole numbers within ±9999, second ≥ first; at most 100 levels. Also gives `vote_gp_chance` |
| `/api/historical_iron_noder_stats` | anyone | `year` (2013) |
| `/api/historical_iron_noder_stats/current` | anyone | — |
| `/api/ip2name` | admins | `ipaddy` |
| `/api/list_html_tags` | anyone | — |
| `/api/log_archive` | anyone | `m`, `y` (this month) |
| `/api/manna_from_heaven` | editors | `days` (30, up to 365) |
| `/api/my_big_writeup_list` | logged-in | `usersearch`, `orderby`, `raw`, `delimiter` |
| `/api/my_recent_writeups` | logged-in (your own count for the past year) | — |
| `/api/newnodes` | anyone (hidden writeups for editors) | `records` (25) |
| `/api/new_users` | editors | `start`, `locked=1` (only the locked accounts, with who locked them) |
| `/api/news_archives` | logged-in (staff weblogs: editors) | `view_weblog` |
| `/api/news_for_noders` | anyone | `nextweblog` |
| `/api/node_heaven_title_search` | admins | `heaventitle` |
| `/api/node_notes_by_editor` | admins | `targetUser`, `gotime`, `start`, `limit` |
| `/api/nodes_of_the_year` | anyone | `year`, `wutype`, `count`, `orderby` |
| `/api/nodetypes` | admins | — |
| `/api/noding_speedometer` | logged-in | `speedyuser`, `clocknodes` (50) |
| `/api/obscure_writeups` | logged-in (five at random) | — |
| `/api/page_of_cool/coolnodes` | anyone | `limit`, `offset` |
| `/api/page_of_cool/editors` | anyone | — |
| `/api/page_of_cool/endorsements/:editor_id` | anyone | — |
| `/api/popular_registries` | anyone | — |
| `/api/recent_node_notes` | editors | `onlymynotes`, `hidesystemnotes`, `page` |
| `/api/recent_registry_entries` | logged-in | — |
| `/api/recent_users` | editors | — |
| `/api/recommendations` | anyone | `signal` (`cool`/`bookmark`), `cooluser`, `maxcools` |
| `/api/registry_information` | logged-in | — |
| `/api/security_monitor` | editors (failed sign-ins and email changes: admins) | `sectype`, `startat` |
| `/api/show_user_vars` | admins; developers, for themselves only | `username` (admins) |
| `/api/simple_usergroup_editor` | anyone (`no_access: 1` with no group to edit) | `for_usergroup` |
| `/api/super_mailbox` | members of a mailbox's usergroup, editors | — |
| `/api/the_catwalk` | logged-in | `ListNodesOfType_Sort` (`nameA`, `nameD`, `createA`, `createD`), `filter_user`, `filter_user_not`, `next` |
| `/api/the_node_crypt` | admins | `startat`, `find` (part of a title), or `opencoffin` (a deleted node's id) |
| `/api/the_registries` | logged-in | `include_empty` |
| `/api/topic_archive` | logged-in | `startat` |
| `/api/trajectory/get_data` | logged-in (guests get `success: 0`) | `back_to_year` |
| `/api/user_drafts` | logged-in (drafts the viewer may find) | `other_user`, `offset`. Your own are at `/api/drafts` |
| `/api/user_relations` | editors | — |
| `/api/user_statistics` | admins | — |
| `/api/usergroup_attendance_monitor` | admins | — |
| `/api/usergroup_discussions` | logged-in (your groups) | `show_ug`, `offset` |
| `/api/usergroup_message_archive` | logged-in group members | `viewgroup`, `max_show` (at most 500), `startnum` |
| `/api/voting_data` | admins | `voteday`[, `voteday2`] or `votemonth` + `voteyear` |
| `/api/voting_oracle` | logged-in (your own votes) | — |
| `/api/what_does_what` | editors (restricted_superdocs and settings: admins) | — |
| `/api/who_is_doing_what` | admins | `days` (2, up to 30) |
| `/api/your_insured_writeups` | editors (their own) | — |
| `/api/who_killed_what` | admins | `heavenuser`, `offset`, `limit` |
| `/api/writeups_by_type` | anyone | `wutype`, `count`, `page` |
| `/api/writeuptypes` | anyone | — (`{success: 1, writeuptypes: [{node_id, title}], hide_by_default}`; `hide_by_default` is 1 if the member hides new writeups by default, or if `?draft_id=` is their own draft and was a writeup before) |

Related mutation: `POST /api/usergroup_message_archive/copy` — group members copy archived group messages to their own inbox (`{ group, message_ids: [...], reset_time? }`).

## Generic Node Creation

### POST /api/node/create

Creates a node by type and title (replaces the legacy `op=new`). Members make e2nodes, drafts and the types whose own permissions name them; admins any type except writeups, which are published from drafts. Body: `{ "type": "<nodetype title or id>", "title": "..." }`. Logged-in users only (401 for guests); the type's create permission applies (403 `Permission denied`). If a node of that type and title already exists, its id is returned instead. Returns `{success: 1, node_id, title}`; an unknown type is 200 `{success: 0, error: "Unknown node type"}` and a missing type/title is 400.

## Client Error Reporting

### POST /api/client_errors

Browser-side error telemetry. Body: `{ "error_type", "message" (required), "context"?, "stack"?, "user_agent"?, "page_build_id"? }`. `page_build_id` is the commit the page came from; it is logged beside `build_id`, the server's, and is older when the page was open during a deployment. Open to guests. Rate-limited per client (a throttled report returns `{success: 1, rate_limited: 1}`). Returns `{success: 1}`; non-POST is 405, and an empty/invalid body or missing message is 400. Browsers also post script policy reports here (`application/csp-report`), logged as `policy_violation`; ones from browser extensions and from blank frames in a page (`about:` addresses, mostly ads) are dropped, and so are crawlers' policy reports and failed script loads (other errors from crawlers are kept).

## Tests

### /api/tests (version 2)
returns ````{"v": 2}````

### /api/tests (version 3)
returns ````{"version": 3}````
Test-only API which is to validate version-acceptance

