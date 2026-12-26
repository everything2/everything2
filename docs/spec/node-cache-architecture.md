# Everything2 Node Cache Architecture

**Author**: Claude Code / Jay Bonci
**Date**: December 2025
**Status**: Technical Analysis
**Last verified: 2026-12-19** (stamp ordering #4735/#4747, group-write versioning #4737) against `ecore/Everything/NodeCache.pm`, `NodeBase.pm`, `Configuration.pm`, `app.psgi`.

> **Changes since Dec 2025 (summary):** `incrementGlobalVersion` is now an atomic upsert
> (`INSERT ... ON DUPLICATE KEY UPDATE version=version+1`); `getGlobalVersion`'s first-version insert
> is idempotent. A per-worker **hydration bundle** (#4423) preloads core nodes as permanent,
> version-exempt residents. `static_cache` dropped `htmlpage`/`opcode` (types removed) and gained
> `stylesheet` (#4419); `permanent_cache` gained `room`; `nodecache_size` default is 1300.
> `NodeBase::cached_stash` adds a per-worker TTL cache for decoded datastash payloads. Per-type cache
> stats (`getStats`) are exposed on the `cache_dump` page.

## Overview

Everything2 uses a multi-layered caching system to reduce database load in a multi-process **PSGI/Starman** environment (Apache is a pure reverse proxy; the application runs in preforked Starman worker processes — mod_perl is gone). The key challenge is **cache coherency** - since each Starman worker process runs in its own memory space, changes made by one worker must be visible to all others.

The solution employs **version-based invalidation**: nodes are tagged with version numbers stored in shared database tables. When any process modifies a node, it increments the global version number, causing other processes to detect stale cached data on their next access.

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────────┐
│                       Starman Worker Process                             │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                    NodeCache (per-process)                       │   │
│  │  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐   │   │
│  │  │  typeCache   │  │   idCache    │  │  CacheQueue (LRU)    │   │   │
│  │  │ {type}{title}│  │  {node_id}   │  │  Doubly-linked list  │   │   │
│  │  │   → data ref │  │   → data ref │  │  permanent + regular │   │   │
│  │  └──────────────┘  └──────────────┘  └──────────────────────┘   │   │
│  │                                                                   │   │
│  │  ┌──────────────┐  ┌──────────────┐                             │   │
│  │  │   version    │  │  verified    │                             │   │
│  │  │ {node_id}    │  │ {node_id}    │                             │   │
│  │  │ local ver #  │  │ per-pageload │                             │   │
│  │  └──────────────┘  └──────────────┘                             │   │
│  │                                                                   │   │
│  │  ┌──────────────┐  ┌──────────────┐                             │   │
│  │  │  paramcache  │  │  groupCache  │                             │   │
│  │  │ {nid}{param} │  │ {nid}{memid} │                             │   │
│  │  └──────────────┘  └──────────────┘                             │   │
│  └─────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                         MySQL Database (shared)                          │
│  ┌──────────────────────────┐                                           │
│  │      version table       │                                           │
│  │  version_id │ version    │                                           │
│  │  (node_id)  │ (counter)  │                                           │
│  │  ────────── │ ─────────  │                                           │
│  │  12345      │ 47         │                                           │
│  │  12346      │ 3          │                                           │
│  └──────────────────────────┘                                           │
└─────────────────────────────────────────────────────────────────────────┘
```

## Cache Layers

### Layer 1: In-Process Node Cache (NodeCache.pm)

The primary cache, storing complete node hashrefs in process memory.

**Key Components:**

| Hash | Purpose | Lifetime |
|------|---------|----------|
| `typeCache` | Name+type → queue data ref | Persistent (across pageloads) |
| `idCache` | node_id → queue data ref | Persistent |
| `version` | node_id → local version number | Persistent |
| `verified` | node_id → 1 if checked this pageload | Per-pageload (cleared in resetCache) |
| `paramcache` | {node_id}{param_name} → value | Per-pageload |
| `groupCache` | {group_id}{member_id} → 1 | Persistent (until group modified) |

Also: `hydrationExempt` (node_id → 1 for hydration-bundle residents; persistent) and `stats`
(hits/misses/evictions/stale; persistent per worker, `getStats`/`resetStats`). Lookups by id count
under `_by_id`, lookups by title under the type (#4373).

**Cache Size:** Controlled by `nodecache_size` in Configuration.pm (default: 1300 nodes)

**Permanent flag:** `NodeBase::getNodeById` caches a node as permanent if its type is in
`static_cache` **or** `permanent_cache`.

### Layer 1b: Hydration Bundle (#4423)

On each Starman worker's first request, `app.psgi` calls `NodeCache::loadHydrationCache`, which reads
a JSON bundle of core nodes (default `/var/everything/hydration/hydration_cache.json`, override
`E2_HYDRATION_CACHE_PATH`; built by `ecoretool hydrate` in `jobs/job_nodepack_builder.pl`). Each node is
inserted via `hydrateNode` as **permanent and version-exempt** (`hydrationExempt`), so it is served
without touching the DB. Nodetypes in the bundle have their derived inheritance fields stripped so
`getType` re-derives them (#4444/#4446). Best-effort: a missing/malformed bundle logs and falls back
to the normal DB path. Dev-only drift check: `E2_HYDRATION_VERIFY=1`.

### Layer 2: Static Cache (No Version Checks)

**NEW (December 2025)**: The `static_cache` is a performance optimization for "code nodes" - database rows that simply identify which Perl module to run. These nodes NEVER change at runtime; they only change via deployment (code changes require ECS task restart).

For static_cache types, `isSameVersion()` returns true immediately without querying the version table. This eliminates ~30 million version table queries per day at 600K pageloads.

```perl
has 'static_cache' => (isa => 'HashRef', is => 'ro', default => sub { {
  # Core type definitions
  "nodetype" => 1,
  "writeuptype" => 1,
  "linktype" => 1,
  "sustype" => 1,

  # Structural/template types
  "nodelet" => 1,
  "container" => 1,
  "theme" => 1,
  "stylesheet" => 1,   # deploy-managed, file-backed CSS (#4419)

  # Code-backed types (delegation modules)
  "htmlcode" => 1,
  "maintenance" => 1,

  # Code-backed document types (Page/Controller classes)
  "fullpage" => 1,
  "superdoc" => 1,
  "superdocnolinks" => 1,
  "restricted_superdoc" => 1,
  "oppressor_superdoc" => 1,
  "ticker" => 1,
  "jsonexport" => 1,

  # Other code-controlled types
  "achievement" => 1,
} });
```

**Properties of static_cache types:**
1. Never evicted from cache (permanent)
2. **No version table queries** - `isSameVersion()` returns 1 immediately
3. Changes only take effect after ECS task restart
4. Covers the 18 types listed above (`htmlpage` and `opcode` were dropped when those nodetypes were removed)

### Layer 3: Permanent Cache (With Version Checks)

Certain nodetypes are cached permanently (never evicted by LRU) but still require version checks because they can change at runtime via the web UI.

```perl
has 'permanent_cache' => (isa => 'HashRef', is => 'ro', default => sub { {
  "usergroup" => 1,
  "setting" => 1,
  "datastash" => 1,
  "room" => 1,
} });
```

**Properties of permanent_cache types:**
1. Never evicted from cache (permanent)
2. **Still require version checks** - can be modified at runtime
3. Changes take effect immediately across all processes
4. Examples: usergroup membership changes, site settings updates

### Layer 4: Global Version Table

The `version` table tracks individual node versions for cross-process invalidation:

```sql
CREATE TABLE version (
  version_id INT(11) NOT NULL,  -- Same as node_id
  version INT(11) NOT NULL DEFAULT 1,
  PRIMARY KEY (version_id)
);
```

**How it works:**
1. When a node is cached, its global version is stored locally as its stamp. A node loaded from the
   database is stamped with the version read **before** its rows (`peekGlobalVersion`, passed to
   `cacheNode`; by title, `getNode` looks up the id first so it can do the same). Reading it after
   the rows would let a change committed between the two reads stamp the old rows with the new
   version, and this worker would serve them as current (#4735). A node with no version row yet is
   stamped -1, so its first check reloads it (the check creates the row): code that creates a node
   and then fixes up its rows without a bump relies on that reload (#4747)
2. When retrieving a cached node, `isSameVersion()` compares local vs global (no row counts as 0)
3. If versions differ, the cached node is stale and re-fetched from database
4. When a node is updated, `incrementGlobalVersion()` bumps the global version via an atomic upsert:
   `INSERT INTO version (version_id, version) VALUES (N, 1) ON DUPLICATE KEY UPDATE version = version + 1`
   (replaced a check-then-insert that raced concurrent workers into duplicate-PK errors)
5. `getGlobalVersion()` inserts a missing row as version 1 with a no-op `ON DUPLICATE KEY UPDATE`, so
   first-version creation is also race-safe

**Current statistics (dev environment, 2026-11-16):**
- 14,204 rows in version table
- Version numbers range from 1 to 4,140

### Type versions (removed)

A `typeversion` table once dropped every cached node of a type when any one of them changed. Reading
it was switched off in December 2025, and the last write to it, a query on every node update, went in
#4668. Production still has the table, with nothing reading or writing it.

### Layer 6: Per-Pageload Caches

Several caches are cleared at the start of each pageload via `resetCache()` / `clearSessionCache()`:

- **verified**: Tracks which nodes have been version-checked this pageload
- **paramcache**: Node parameter values

This prevents redundant database queries within a single request while ensuring fresh data on each new request.

## Cache Lifecycle

### Node Retrieval Flow

```
getNodeById(id, selectop)
    │
    ├─ if selectop != 'nocache'
    │      │
    │      └─ getCachedNodeById(id)
    │              │
    │              ├─ Found in idCache?
    │              │      │
    │              │      └─ isSameVersion(NODE)?
    │              │              │
    │              │              ├─ Already verified this pageload? → Return cached
    │              │              │
    │              │              ├─ Type verified this pageload? → Return cached
    │              │              │
    │              │              └─ Check global version table
    │              │                      │
    │              │                      ├─ Same version → Mark verified, return cached
    │              │                      │
    │              │                      └─ Different → Return undef (cache miss)
    │              │
    │              └─ Not found → Return undef
    │
    ├─ if selectop == 'force' or cache miss
    │      │
    │      └─ Fetch from database
    │
    └─ if selectop != 'nocache' and node fetched
           │
           └─ cacheNode(NODE, permanent?)
                   │
                   ├─ If already cached → removeNode first (update case)
                   │
                   ├─ Add to CacheQueue
                   │
                   ├─ Update typeCache, idCache, version hashes
                   │
                   └─ purgeCache() if over maxSize
```

### Node Update Flow

```
updateNode(NODE)
    │
    ├─ Write to database
    │
    ├─ incrementGlobalVersion(NODE)
    │      │
    │      └─ INSERT INTO version ... ON DUPLICATE KEY UPDATE version=version+1
    │
    └─ bumpVersionAndRecache(NODE)
           │
           ├─ incrementGlobalVersion(NODE) (as above)
           │
           ├─ Version now exactly this worker's stamp + 1? → cacheNode(NODE) with it
           │
           └─ Otherwise another process changed the node too → drop it; the next read reloads
```

The targeted user writers (`Everything::Request` recording `lasttime`, `Application::updatePassword`,
the password-reset migration) use `bumpVersionAndRecache` the same way. Re-stamping with whatever
version is current after the bump would mark a copy missing the other change as current (#4735).
Hydration-bundle residents are version-exempt and keep the plain bump + re-cache.

Everything else saves through `updateNode`, not raw SQL on a node table: a raw write leaves every
other worker's copy current until something bumps the version (#4749). A change `updateNode` can't
make, a node's type (publish, removal, the nodetype changer) or the order of an e2node's writeups,
is written directly and followed by `incrementGlobalVersion` and `removeNode`. Tests:
`t/360_autosave_workers.t`, `t/361_node_writes_all_workers.t`.

Group membership changes go through `insertIntoNodegroup` / `removeFromNodegroup` /
`replaceNodegroup`, each of which bumps the **group's** version, so other workers' `isSameVersion`
check drops their `groupCache` entry and reloads the group. The usergroups, nodegroups, category,
polls/poll-creator and drafts APIs use these helpers and `updateNode` rather than raw SQL
(#4737/#4739/#4618). Cross-worker regression tests: `t/242_group_changes_all_workers.t`,
`t/243_poll_changes_all_workers.t`, `t/244_category_changes_all_workers.t`.
`updateNode` writes each field that differs from the stored row, so load the node fresh
(`getNodeById($id, 'force')`) when the save runs alongside other writers to the same node, as
draft saves do (#4750); a copy older than the request could otherwise put back a change made
meanwhile on another worker. Autosaves also read it inside a transaction with the save, so a
change that lands between the two (a publish) isn't put back (#4749).

### Per-Pageload Reset Flow

At the start of each request, `Everything::initEverything()` (called from `HTML::mod_perlInit` and the API dispatch path in `app.psgi`) calls `clearSessionCache()`:

```
clearSessionCache() / resetCache()
    │
    └─ Clear paramcache, verified
```

## CacheQueue (LRU Eviction)

The `CacheQueue` implements a doubly-linked list for O(1) LRU operations:

```perl
# Structure
{
  queueHead => { item => "HEAD", prev => ..., next => ... },
  queueTail => { item => "TAIL", prev => ..., next => ... },
  queueSize => N,
  numPermanent => M
}
```

**Operations:**
- `queueItem(NODE, permanent)` - Add to end of queue. O(1)
- `getItem(data)` - Get node and move to end (MRU). O(1)
- `getNextItem()` - Remove oldest non-permanent node. O(1) amortized
- `removeItem(data)` - Remove specific node. O(1)

**Eviction:** When cache exceeds `maxSize`, oldest non-permanent nodes are removed until under limit.

## Identified Issues and Performance Concerns

### Issue 1: Version Table Growth

**Problem:** The version table grows unbounded. Every node that has ever been cached gets an entry, and entries are never removed.

**Current State:** 1,782 rows in dev, potentially much larger in production.

**Impact:** Each version check is O(log n) on the primary key. Not critical with current size, but could become problematic.

**Mitigation:** The code comments suggest periodically deleting rows with low version numbers:
```sql
DELETE FROM version WHERE version < 50;
```

### Issue 3: Database Query Per Version Check (RESOLVED - December 2025)

**Historical Problem:** Every cache hit required a database query to the version table (unless already verified this pageload).

**Resolution:** The `static_cache` configuration in Configuration.pm now skips version checks entirely for code-backed types:

```perl
sub isSameVersion {
    # NEW: Skip version check entirely for static_cache types
    return 1 if exists $Everything::CONF->static_cache->{$$NODE{type}{title}};

    return 1 if exists $this->{verified}{$node_id};

    my $ver = $this->getGlobalVersion($NODE);  # Only for non-static types
    ...
}
```

**Impact:** Eliminates ~30 million version table queries per day at 600K pageloads. Code-backed types (18 types) have zero version table overhead; hydration-bundle residents are likewise exempt (`hydrationExempt` check, which also covers Guest User).

### Issue 4: No Group Cache Invalidation (RESOLVED - December 2025)

**Historical Problem:** The `groupCache` tracked usergroup membership but had no version invalidation mechanism. When group membership changed, the cache was only invalidated via `groupUncache()` call in the modifying process. Other Starman workers had stale group membership data until their cache entry was naturally evicted.

**Resolution:** Modified `isSameVersion()` to also invalidate the `groupCache` entry when a version mismatch is detected:

```perl
sub isSameVersion {
    ...
    if($ver == $this->{version}{$$NODE{node_id}}) {
        $$this{verified}{$$NODE{node_id}} = 1;
        return 1;
    }

    # Version mismatch - also invalidate groupCache for this node.
    # This ensures usergroup membership changes propagate correctly.
    delete $this->{groupCache}{$$NODE{node_id}};

    return 0;
}
```

**How it works:**
1. When a usergroup's membership changes, `incrementGlobalVersion()` bumps the version
2. Other Starman workers still have the old version cached
3. On next access (e.g., `isApproved()` → `isGod()` → `existsInGroupCache()`), the node is fetched first
4. `isSameVersion()` detects the version mismatch and clears the `groupCache` entry
5. The next `hasGroupCache()` check returns false, triggering a fresh `selectNodegroupFlat()` call
6. Fresh membership data is cached with the new version

**Impact:** Usergroup membership changes (add/remove user from gods, editors, chanops, etc.) now propagate correctly to all Starman workers on next access.

### Issue 5: Permanent Cache Can Grow Unbounded

**Problem:** Permanent nodes are never evicted from the LRU queue. If numPermanent >= maxSize, the cache auto-doubles to prevent infinite loops:

```perl
if($this->{nodeQueue}->{numPermanent} >= $this->{maxSize}) {
    $this->setCacheSize($this->{maxSize} * 2);  # Double the cache!
}
```

**Impact:** Memory usage can grow unexpectedly if many permanent-type nodes are cached.

## Short-Term Performance Improvements

### 2. Batch Version Preloading

Add method to preload versions for commonly-accessed nodes:

```perl
sub preloadVersions {
    my ($this, @node_ids) = @_;
    return unless @node_ids;

    my $ids = join(',', map { int($_) } @node_ids);
    my $csr = $this->{nodeBase}->sqlSelectMany(
        'version_id, version', 'version', "version_id IN ($ids)"
    );

    while (my $row = $csr->fetchrow_hashref) {
        # Pre-verify these for this pageload if versions match
        if ($this->{version}{$row->{version_id}} == $row->{version}) {
            $this->{verified}{$row->{version_id}} = 1;
        }
    }
}
```

### 3. Version Table Cleanup Cron

Add periodic cleanup of stale version entries:

```perl
# In a cron job or maintenance task
sub cleanupVersionTable {
    my ($DB) = @_;

    # Remove version entries for deleted nodes
    $DB->{dbh}->do(q{
        DELETE v FROM version v
        LEFT JOIN node n ON v.version_id = n.node_id
        WHERE n.node_id IS NULL
    });

    # Optionally: Remove low-version entries (rarely modified nodes)
    # $DB->{dbh}->do("DELETE FROM version WHERE version < 10");
}
```

### 4. Cache Hit Rate Monitoring (BUILT, differently)

`NodeCache` now tracks per-type `hits`/`misses`/`evictions`/`stale` in `$this->{stats}`
(`getStats`/`resetStats`), and the `cache_dump` page (`Everything::Page::cache_dump`) shows them along
with `NodeBase::cached_stash_stats`. The original proposal was:

```perl
# Add to NodeCache
sub getCacheStats {
    my ($this) = @_;
    return {
        cache_size => $this->getCacheSize(),
        max_size => $this->{maxSize},
        permanent_count => $this->{nodeQueue}->{numPermanent},
        types_cached => scalar keys %{$this->{typeCache}},
        version_checks => $this->{stats}{version_checks} // 0,
        cache_hits => $this->{stats}{cache_hits} // 0,
        cache_misses => $this->{stats}{cache_misses} // 0,
    };
}
```

## Configuration Reference

| Setting | Location | Default | Purpose |
|---------|----------|---------|---------|
| `nodecache_size` | Configuration.pm | 1300 | Max non-permanent nodes |
| `static_cache` | Configuration.pm | 18 types | Never evicted, never version-checked |
| `permanent_cache` | Configuration.pm | 4 types | Never evicted, still version-checked |
| `E2_HYDRATION_CACHE_PATH` | env | `/var/everything/hydration/hydration_cache.json` | Hydration bundle location |
| `static_nodetypes` | Configuration.pm | varies | Whether nodetypes are cached permanently |

## Files Reference

| File | Purpose |
|------|---------|
| `ecore/Everything/NodeCache.pm` | Main cache implementation |
| `ecore/Everything/CacheQueue.pm` | LRU queue data structure |
| `ecore/Everything/NodeBase.pm` | Database layer, calls cache methods |
| `ecore/Everything/Configuration.pm` | Cache configuration |
| `app.psgi` | Loads the hydration bundle once per worker |
| `ecore/Everything/Page/cache_dump.pm` | Cache stats display |
| `jobs/job_nodepack_builder.pl` | Builds + uploads the hydration bundle |

## See Also

- [CLAUDE.md](../CLAUDE.md) - Development guidelines
- [NodeBase.pm](../ecore/Everything/NodeBase.pm) - Database layer documentation
