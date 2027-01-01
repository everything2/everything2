# Object-Model Plan — DBIx::Class evaluated and REJECTED; finish `Node::*` on Object::Pad

> **Status (verified 2026-12-19):** **DBIx::Class is not the plan.** Decided 2026-06-29: keep NodeBase as the
> storage engine, finish `Everything::Node::*` as the ORM, and move from Moose to Object::Pad. Read the
> **DECISION** section; everything from "Ground truth" down is the May 2026 evaluation, kept as the record,
> and its DBIC "recommendations"/"next steps" are superseded. **Step 1 (#4178, Globals) is done, and so is
> step 2: `Everything::API`, `Everything::Page`, `Everything::Controller` and their subclasses are Object::Pad
> classes (2026-12-27). So are the classes of step 3, the nodes, and
> each type's logic is out of `Application.pm` (2026-12-29). So are the maintenance
> hooks: `NodeBase` calls `on_insert`, `on_save` and `on_delete` on the node.**

**Created**: 2025-12-06 (original)
**Rewritten**: 2026-05-24 (this revision)
**Status**: ✅ **Direction decided 2026-06-29 — see the DECISION section below.** (The evaluation that follows is the reasoning that led there; kept as the record.)
**Prior version**: The Dec 2025 draft made architectural recommendations based on an incomplete reading of the codebase. This rewrite is grounded in a fresh survey of NodeBase, Node, and SQL call patterns done 2026-05-24.

---

## The question this doc answers

Is it worth migrating Everything2's data access layer to **DBIx::Class** — and if so, what's the realistic shape of that migration given how the codebase actually uses NodeBase today?

The TL;DR up front, so you don't have to read the whole thing:

> **Superseded by the DECISION section immediately below (2026-06-29).** The "consider DBIC for new
> tables" carve-out is also retired — DBIC is dead. The paragraph is kept because its blast-radius
> reasoning is exactly what drove the decision.

**Mostly no, with one carve-out.** A full DBIC adoption is more expensive and less rewarding than the prior plan suggested, because most SQL in this codebase bypasses the Node domain layer and goes straight to NodeBase wrappers — so a "DBIC under NodeBase, Node preserved on top" architecture doesn't actually shrink the migration scope. The recommended path is more modest: **parameterize the existing SQL surface (security + reliability win), adopt sqitch for schema migrations (the genuinely missing piece), and consider DBIC only for genuinely new tables introduced post-MySQL**. Full DBIC adoption stays as a "if there's ever a real ORM reason" deferred option, not a 6-12 month commitment.

---

## DECISION (2026-06-29): DBIC is dead. Finish `Node::*` as our ORM, on Object::Pad.

The question this doc opened with is answered: **no DBIC — not full adoption, not the Path-2 "new tables" carve-out.** The reframe that settles it: **E2's domain is *nodes*, not tables.** Every entity is a `node` row + type-specific table rows joined by `sqltablelist` (multi-table inheritance), plus a VARS blob, plus nodegroup membership. DBIC models tables; it has no native concept of that. You'd have to rebuild a node abstraction *on top of* DBIC — at which point DBIC is just a connection-manager/query-builder under your node layer, and you pay its 30–50% latency tax + DSL surface for the slice you don't use. **Wrong shape, not just wrong size.**

And we needn't build a node abstraction, because **we already have one: `Everything::Node::*`** (63 subclasses with relationship methods, JSON serialization, permission checks). It's a domain/ORM layer that happens to call NodeBase for persistence. **The move is to finish it, not replace it.**

### The direction
- **NodeBase stays as the storage engine.** Modernize in place (parameterized SQL, a txn helper). *Keep the MTI loader* — it's the thing DBIC can't do and the thing that makes nodes work. Asset, not debt.
- **Ditch Moose for Object::Pad** across the codebase. Object::Pad is the prototype for core `class`, and we're on **perl 5.40** (which ships `feature 'class'`) — so this is adopting the idiom Perl OO is *becoming*, not a bespoke bet. Wins: real `field` encapsulation (kills the blessed-vs-hashref footgun — our #1 recurring bug class, the `$USER->{title}` vs `$user->title` split), lower per-object cost (matters at NodeCache scale), a non-dead-end OO system. Object::Pad and Moose **coexist in-process**, so it's incremental, suite-green between each class.
- **The ergonomics DBIC was wanted for** (relationship navigation, query builder) are a few hundred lines on `Node::*` shaped like *our* model — add the 3–4 patterns we use, skip the DSL.

### The cutover sequence (all post-mutation-thread #4416 — closed, so this is now unblocked)
Convert settled surfaces, not moving ones. The mutation thread had to finish first, and it has.
1. **`Everything::Globals` / Configuration (#4178)** — *first, and load-bearing.* Scope its "done" to the milestone **"the controller bases no longer consume a Moose role."** Moose-roles → Pad is the one genuinely non-mechanical part of this migration; doing Globals first dissolves it before it reaches the API base. ✅ **Done 2026-12-27.** `use Everything::Globals` and `use Everything::HTTP` give any class (Moose, Object::Pad or plain) the methods directly; the API and Page bases take no role. The services stay one per process: a Starman worker serves one request at a time, so moving them to a per-request object would change every signature and fix nothing. What depends on the request is already on `Everything::Request`. The rule for what goes in Constants, Configuration and Globals is at the top of `Globals.pm`.
2. **Controllers (`Everything::API` + `Everything::Page`)** — mechanical once the role's gone (`class … :isa(...)` + `method`), every one `t/`-guarded; the mutation thread is already thinning the Pages. ✅ **Done (2026-12-27).** `Everything::Guard` (#4463) took the place of every `around` first, then the base, its subclasses and the `Everything::Roles::*` roles they use became Object::Pad together, because a Moose class can't extend an Object::Pad one. Handlers are still `sub`s taking `$self`, which works in both kinds of class: only what reads a `field` needs `method`, so turn a handler into a `method` when you're changing it anyway. The pages, the per-nodetype controllers and the `Everything::Security::*` and `Everything::XMLTicker` roles followed the same way.
3. **`Everything::Node::*`** — last. ✅ **The classes are Object::Pad (2026-12-27).** Only five places reached inside a node object, far fewer than expected here: the raw access is to rows (`NODEDATA` hashrefs), which are still plain hashes. A node object used as a hash finds nothing, as before, and writes `A node object was used as a hash at …` to the log, so any place that was missed shows itself. What's left is the point of it all: moving each type's logic out of `Application.pm`. *The plan as written:* Object::Pad fields aren't hash-accessible, so converting a Node class breaks every `$obj->{slot}` poker; the earlier phases pull most call sites into clean blessed-method style first, concentrating the remaining pokes into the real long pole — **`Application.pm`** (raw hashref access by design), *not* the mostly-clean subclasses (59 as of Nov 2026).
4. **PluginFactory teardown** (#4261) — the payoff: once controllers are plain classes, the Moose-flavored factory loses its reason to exist; swap it for a plain dispatch table. *(2026-12-27: `PluginFactory` is Object::Pad now and 80 lines. The issue also asks for classes to load when first used; under Starman that would cost memory, since what the parent loads before it forks is shared by every worker.)*
5. **The rest** — ✅ done 2026-12-27: the routers, `Request`, `Response`, `HTMLShell`, the datastashes, cron, preferences and permission results. `Configuration` became a plain class instead, so tests can change a setting with `local`. Moose went with Paws on 2026-12-29 (#5129): `Everything::AWS` makes the few AWS calls.

### The database layer: staying on DBI

Decided 2026-12-28. DBI stays, and so does `NodeBase` as the only thing that talks to it. DBI is the driver
interface, like JDBC: nothing would be gained by replacing it. What changes is where the queries are and how
they're written:

1. **Every SQL helper takes placeholder values** (#5093): `sqlSelect`, `sqlSelectMany` and `sqlSelectHashref`
   as the fifth argument, `sqlUpdate` as the fourth, `sqlDelete` as the third. No separate `sqlSelectParam`.
   The values to store in `sqlUpdate` and `sqlInsert` are quoted for you, as they always were.
2. **No new values joined into the SQL** (#5094). `t/513_joined_values.t` counts them in each file, against
   `t/fixtures/joined_values.txt`, and a count can only go down.
3. **A query moves into the class it belongs to, and changes to placeholders when it does.** The APIs hold
   about half of the direct queries. No mass conversion.
4. **A failed query stops the request in production, as it does in development** (#5095): `RaiseError` is on
   everywhere. A single write the database refuses because of a deadlock is tried again first
   (`NodeBase::executeQuery`); a transaction is tried again by `transactionWrap`.

Once a type's queries are all in its class, loading its tables only when they're needed, or keeping rarely used
columns as JSON, is a change in one place.

```perl
$DB->sqlSelect('title', 'node', 'node_id=?', '', [$id]);
$DB->sqlUpdate('message', { archive => 1 }, 'message_id=? AND for_user=?', [$id, $user_id]);
$DB->sqlDelete('vote', 'vote_id=? AND voter_user=?', [$id, $user_id]);
my $marks = join ',', ('?') x @ids;    # a list of values
$DB->sqlSelectMany('title', 'node', "node_id IN ($marks)", '', \@ids);
```

### Schema (sqitch) is a parallel track, not part of this
Independent of the OO work (schema, not objects). **The first part is done (#5219):** `db/schema/` is a sqitch project whose baseline is production's tables, and dev databases are made with it. Connecting production is next ([schema-and-fixtures.md](schema-and-fixtures.md)). As planned before that: The `nodepack/dbtable/` XML is a jank **dev-bootstrap reference snapshot, not a managed schema applier** — so sqitch has *no* coexistence problem; it becomes the **first** real migration mechanism. Baseline from **prod's actual schema** (dumped — the XML has drifted). Dev-pipeline wiring is an afternoon; the care goes into prod-migration discipline (expand/contract, online DDL on big tables, `sqitch revert`). See Phase 9 + [docs/schema-and-fixtures.md](schema-and-fixtures.md).

### What still holds from the evaluation below
The blast-radius math is exactly why this is the answer. Re-counted **2026-06-29: ~680 wrapper calls + 66 raw `$dbh->prepare` ≈ 746** SQL sites bypassing Node (the May "~750" holds), with the **API layer now the largest single bucket (~203)** — concentrated by the API-ification but still *raw* SQL, not thin-over-model. That's why a full DBIC callsite migration (Paths 3/4) never penciled out for a solo maintainer, and why Path 1 ("modernize in place") was right. **This decision *is* Path 1, made concrete: the in-place modernization is Object::Pad, and the domain layer we're finishing is the ORM.**

---

## Ground truth (what the codebase actually looked like, 2026-05-24 — historical snapshot)

> Counts below are from May 2026. Since then: `Apache::DBI` is gone (NodeBase uses `connect_cached`),
> NodeBase has a `transactionWrap` helper, there are 59 `Node::*` subclasses and ~296 `t/` files (2026-12-19).

### NodeBase

- **2,955 LOC, 71 public methods**, 7 of which are the SQL wrappers (`sqlSelect`, `sqlSelectMany`, `sqlSelectHashref`, `sqlInsert`, `sqlUpdate`, `sqlDelete`, `executeQuery`)
- Single DBI connection per instance, mod_perl-era assumption that `Apache::DBI` does the pooling externally
- Cache integration on reads is **transparent** (`getNodeById` checks cache before SQL); on writes it's **manual** (callers must invalidate)
- Owns the multi-table-inheritance join construction (`getNodetypeTables`, `getNodeCursor`)

### Node domain layer

- **63 Moose subclasses**, all using modern Moose (`extends 'Everything::Node'` or `extends 'Everything::Node::document'`)
- Sizes range from trivial (`achievement.pm` — 6 LOC, 0 methods) to substantial (`user.pm` — 789 LOC, 57 methods)
- Methods are a mix of accessors, business logic, JSON serialization (`json_display` / `json_reference`), and permission checks
- This layer is **solid** — well-encapsulated, well-tested implicitly via API tests, no obvious modernization debt

### Where SQL actually happens

This is the key fact the old plan understated:

- **~750 SQL-method call sites in `ecore/`** — `sqlSelect` (248), `sqlSelectMany` (177), `sqlInsert` (122), `sqlDelete` (77), `sqlUpdate` (69), `sqlSelectHashref` (59)
- **~80% use bare string WHERE clauses** — not parameterized. Example: `$DB->sqlSelectHashref('*', 'pollvote', "vote_user=$user_id AND pollvote_id=$poll_id")` — quoting is ad-hoc via `$dbh->quote()` or naming conventions
- **~20% use hashref data** for INSERT/UPDATE, which IS auto-quoted: `$DB->sqlInsert('pollvote', { vote_user => $uid, ... })`
- Direct controller/API code bypasses Node objects: spot-checked `cool.pm` has 12 raw SQL calls; `polls.pm` has 5; `writeups.pm` has 0 (it correctly uses Node methods)

### Multi-table inheritance — confirmed real and still used

- Each nodetype has an `sqltablelist` field declaring which tables to join (e.g., writeup → `"document,writeup"`)
- Loading a writeup-typed node generates `SELECT * FROM node LEFT OUTER JOIN document ... LEFT OUTER JOIN writeup ... WHERE node_id=?`
- Effectively static per nodetype but technically stored as data; cached in `typeCache` and re-fetched on cache miss
- Any ORM migration has to either reproduce this pattern (DBIC ResultSetManager subclass) or move to a static schema per node type

### What's NOT there

- **Zero DBIx::Class** anywhere in the codebase
- **Zero abandoned ORM experiments** — this is a clean greenfield decision, no cruft
- **No parameterized statements** (placeholders); everything is string-interpolation + `quote()`
- **No schema migration framework** in production; dev databases have one (`db/schema/`, #5219)

### Test coverage of the data layer

- 105 `.t` files in `t/`; 57 (54%) touch a NodeBase SQL method directly
- Tests are integration-level (against a real MySQL container), not unit-level
- Only 1 dedicated NodeBase test file (`005_sql_injection_fixes.t`); the rest test via API endpoints

---

## Why the prior plan got it wrong

The Dec 2025 plan proposed a "two-layer architecture": replace NodeBase's persistence with DBIC under the hood, preserve all 63 Node subclasses on top, expose the same external API. The argument was that this would let controllers keep doing `$writeup->author` etc. while DBIC's benefits (prepared statements, query builder, relationship navigation) become available where needed.

The plan **wasn't wrong about the dual-layer idea** — that's a defensible architecture. The problem is the **blast-radius estimate**. The plan assumed most callers went through Node objects, so refactoring NodeBase was a contained interior change. The survey shows the opposite: **the ~750 raw SQL call sites in controllers and APIs bypass Node entirely and call NodeBase wrappers directly**. So:

- "Refactor NodeBase internally" doesn't help these 750 sites — they keep calling `$DB->sqlSelect("...", "foo")` and getting back hashrefs, exactly as before. The DBIC benefits are invisible to them.
- To actually get DBIC benefits at these 750 sites, you need to refactor each one to use a `$schema->resultset('Foo')->search(...)` pattern. That's a 6-12 month chore by itself, with no incremental milestones.
- **Or** you accept that NodeBase remains the persistence boundary forever, with DBIC as an internal implementation detail no one touches — at which point you've spent significant effort to swap engines under a stable abstraction with no user-visible benefit.

The dual-layer idea works architecturally. It just doesn't deliver the value its proponents imagine.

---

## Real pain points of the current setup

Before evaluating paths forward, here are the genuine problems with NodeBase as it stands:

1. **String-WHERE-clause SQL injection surface.** ~80% of SQL calls interpolate values into WHERE strings. Callers are *supposed* to `$dbh->quote()` first, but as the April 2026 audit found ([docs/modernization-priorities.md](modernization-priorities.md) Priority 3), this is observed in the breach. Real fixes have happened (the doc's claim of "~15 vulnerabilities" was stale by the time it was re-audited), but the *pattern* is still there for new code to perpetuate.
2. **No relationship navigation.** Each Node subclass writes its own bespoke methods for relationships: `$user->writeups()`, `$writeup->author()`, etc., each a hand-written `sqlSelect`. DBIC's `has_many` / `belongs_to` would auto-generate these.
3. **No query builder.** Complex queries are constructed by string concatenation. DBIC's `->search({ field => $val, other_field => { '>' => 100 } })` is safer.
4. **No schema introspection.** You can't ask the codebase "what columns does the writeup table have." You have to read `db/schema/`.
5. **`Apache::DBI` dependency.** NodeBase assumes Apache::DBI is doing connection pooling. With PSGI/Plack migration coming, this assumption needs to change anyway. (Resolution: `DBI->connect_cached` works under PSGI; switch is one-line.)
6. **No transaction abstraction.** Nothing in NodeBase exposes BEGIN/COMMIT cleanly; transactions are handled (when at all) by direct `$dbh->begin_work` calls scattered around.

DBIC addresses 1, 2, 3, 5. Doesn't address 4 (separate concern — sqitch). Addresses 6 only weakly (DBIC has `txn_do` but it's still on the caller).

But DBIC also brings costs:

- **Runtime overhead.** DBIC adds 30-50% latency vs raw DBI for simple queries. On a workload where 50%+ of node fetches hit NodeCache (per production Performance Insights data), this matters less than it sounds; but for the long tail it's real.
- **Memory.** Each DBIC `Result` row is a Moose object with overhead. Multiplied by NodeCache's ~3GB working set, this is non-trivial.
- **Learning surface.** DBIC's DSL is large. Future-you debugging a slow query needs to understand DBIC's query-planning behavior, prefetch strategy, etc.
- **Schema generation churn.** Every schema change means regenerating Result classes. With no migrations framework today, this is a step you skip; with sqitch + DBIC, it's one more thing to keep in sync.

---

## Realistic paths forward (ranked by ROI)

### Path 1: Don't migrate to DBIC. Modernize NodeBase in place.

**What this looks like:**
- Add a parameterized-query convenience: `$DB->sqlSelectParam('*', 'table', 'col = ?', [$value])` that auto-binds. Migrate existing call sites opportunistically.
- Replace `Apache::DBI` with `DBI->connect_cached` as part of the PSGI migration.
- Add a thin "Result row" wrapper around the hashref returns so callers can have light typing / accessors without a full ORM (`$DB->sqlSelectAsRow('Writeup', ...)`).
- Adopt sqitch for schema migrations (separate concern — see [docs/schema-and-fixtures.md](schema-and-fixtures.md)).
- Leave Node domain layer untouched.

**Effort:** 4-8 weeks total, spread out, low-risk. Opportunistic — every new SQL call uses the parameterized helper; old ones are migrated when touched for other reasons.

**Value:** Closes the SQL-injection pattern, makes future code safer, gets the PSGI prerequisite in place. Doesn't deliver DBIC's relationship / query-builder ergonomics — but if those weren't deal-breakers for the last 25 years they probably aren't now.

**This is my recommendation.**

### Path 2: Sqitch for schema + DBIC for new tables only

**What this looks like:**
- Path 1, plus:
- Sqitch baseline captures current schema. Every schema change post-baseline is a sqitch change file.
- **New tables added post-baseline use DBIC**. (Example: when we add `user_oauth` for social login, build it with a DBIC Result class.)
- Old tables continue to be accessed via NodeBase. No retroactive migration of existing call sites.
- Over years, the DBIC surface grows organically as new features add new tables.

**Effort:** Path 1's 4-8 weeks, plus a few days to bootstrap sqitch + DBIC infrastructure (the Schema module, the loader, the `t/` integration), plus per-new-table effort that's about the same as just writing nodepack XML would have been.

**Value:** New features get DBIC benefits where they matter. Old code is left alone. Zero retroactive risk. The ORM grows where pressure justifies it; nowhere else.

**This is a defensible alternative to Path 1.** Costs marginally more upfront for the DBIC infrastructure; pays back the first time you add a non-trivial new table.

### Path 3: Full DBIC adoption with NodeBase as backwards-compat shim

This is the prior plan's recommendation. Rebuild NodeBase as a DBIC-backed shim that exposes the same `sqlSelect` etc. API. Node subclasses unchanged on top.

**Effort:** 4-6 months of focused solo work. Significant testing, performance benchmarking, cache-integration work.

**Value:** Internal modernization, but the ~750 callsites still call `sqlSelect`-style and get hashrefs — they see no benefit. Unless you ALSO commit to a years-long callsite migration to use DBIC's query interface directly, you've done a lot of work for an invisible internal change. The performance regression risk is real (30-50% latency penalty on cache misses).

**Not recommended** as a standalone project. The argument for it only makes sense if it's a stepping stone to Path 4, which is...

### Path 4: Full DBIC adoption, including callsite migration

Path 3 plus a 6-12 month effort to migrate the 750 call sites to use DBIC's query interface directly.

**Effort:** 12-18 months of work. Has to be done in coordinated phases (you can't have controller A using DBIC and controller B using NodeBase querying the same table — connection management gets weird). Lots of regression risk.

**Value:** Full DBIC ergonomics across the codebase. New code is cleaner. Onboarding new developers is easier (DBIC is a known quantity in the Perl world; NodeBase isn't).

**Defer indefinitely.** This would be a multi-year project competing against PSGI migration, cost optimization, React simplification, social login, and the 8-9 other things ahead of it in the roadmap. The ROI doesn't pencil out for a solo-maintained codebase.

---

## What changed in this evaluation vs the prior version

| Question | Prior plan said | This eval says |
|---|---|---|
| Should we adopt DBIC? | Yes, with dual-layer architecture | Mostly no; modernize NodeBase in place |
| Effort estimate | 6-12 months | 4-8 weeks (Path 1) or 12-18 months (Path 4) |
| Risk level | High | Low (Path 1) or High (Path 4) |
| Compatibility strategy | Dual-layer with shims | Direct in-place modernization |
| What's the prerequisite | React migration done | MySQL 8.4 done; PSGI either done or in flight |

The biggest factual delta is the blast-radius re-evaluation. The prior plan implicitly assumed Node was the dominant interface; the survey shows ~750 raw SQL call sites bypassing Node, which makes any internal NodeBase swap a heavy investment for invisible gains.

---

## Sequencing (where this lands in the global roadmap) — SUPERSEDED (see DECISION)

Per [docs/DEVELOPER-ROADMAP.md](DEVELOPER-ROADMAP.md):

- **Path 1** ("modernize NodeBase in place" + sqitch) slots cleanly into post-MySQL work. The PSGI migration already needs to replace `Apache::DBI` with `DBI->connect_cached`; that's the natural moment to also introduce the parameterized-query helper. Sqitch adoption is independent and can land anytime post-MySQL.
- **Path 2** is Path 1 plus a small DBIC bootstrap, triggered by the first post-MySQL feature that needs a new table (likely **social login**'s `user_oauth` table). The marginal cost is low if you're already building sqitch.
- **Path 3/4** are not in the roadmap and shouldn't be unless the cost/benefit picture changes materially.

---

## What to do next (concrete) — SUPERSEDED by the DECISION section

*(Historical. Items 1 and 3 happened (MySQL first; `connect_cached` landed with PSGI). Item 5's DBIC
carve-out is dead. Current next step: #4178, then controllers → Object::Pad.)*

If you agree with Path 1 (or Path 1 + 2):

1. **No code changes now** — MySQL 8.4 migration has priority through July
2. **In Phase 2 of MySQL prep** (the staging validation work), add a `sqlSelectParam` helper to NodeBase as a forward-compatible idiom. Don't refactor any callers yet; just have the helper available.
3. **PSGI work** (Phase 4 in the roadmap) replaces `Apache::DBI` with `DBI->connect_cached`. That's the natural moment to also start using `sqlSelectParam` in new code.
4. **Sqitch adoption** lands as a follow-up (currently slotted as Phase 9 in the roadmap, "Schema migration framework"). Can come earlier if MySQL upgrade work surfaces a need.
5. **Path 2's DBIC carve-out** — when social login work begins (Phase 4 in roadmap), evaluate then whether the new `user_oauth` table is a good first DBIC adoption. Could go either way; defer the decision until it's on the table.

If you eventually decide DBIC is unavoidable (Path 4), the lift can be sequenced after PSGI lands; PSGI removes a bunch of Apache-era assumptions that would complicate any ORM work.

---

## Node creation: API-controller vs model split (the seam the ORM should fix)

**Added 2026-06-21.** Surfaced concretely by the `op=new` → `/api/node/create` migration (#4340). Tackle this *after* the existing controllers are scraped clean (the op=*→API and htmlcode burndown), as part of strengthening the `Node::*` domain layer.

### The problem, stated as a layering rule
- **API controller = the HTTP boundary.** Parse the body into a params hash, do request-level auth (guest? session?), call a domain operation, map result/errors to HTTP status + JSON. **No business rules.**
- **Model (`Node::<type>`) = the domain.** "What is a valid category, who may create one, with what owner" is an invariant of the *category*, not of HTTP.

By that rule, two things are currently in the wrong place:
1. The **maintainer validation in `Everything::API::category::create`** (added in #4340) is domain logic living in a controller. Pragmatic interim; it belongs in the model.
2. *(As of June. #4688 has since moved most of them; see the status below.)* The legacy **`<type>_create` maintenance hooks** (`Everything::Delegation::maintenance`) *are* per-type creation logic — but implemented as a side effect of `insertNode` that reads the **global `$Everything::HTML::query`**. That request-coupling is exactly why `category_create` silently broke when the request shape changed (form POST → JSON): the hook kept reading a `maintainer` param the JSON API never sends, so every new category defaulted to creator-owned. **A model method taking explicit params could not have broken that way** — the regression is the strongest argument for the refactor.

### What "right" looks like
- **`Node::<type>->create($author, $params)`** is the single canonical creator per type. It absorbs: create-permission (`can_create_type`/`canCreateNode`), param validation (the maintainer rule, required fields, uniqueness), construction (insert + field-setting), and invariants/side-effects (notifications, search indexing — i.e. the `<type>_create` maintenance hooks get **lifted into here and the hooks retired**). Returns the new object or throws a typed domain error.
- **API controllers become uniform and thin** for every type: guest-guard → `JSON_POSTDATA` → `Node::<type>->create` → map domain error to 400/403/409 → envelope the node_id. `category::create` shrinks to ~10 lines with no rules in it.
- **`insertNode` stops being the creation *path*.** Creation goes through the model method; `insertNode` is the low-level primitive the model calls, not a place that re-runs business logic off request globals.

### Generic vs per-type endpoint
Delegation: **yes**. Delegation target: **the model**, not a type-aware controller. The endpoint *surface* is secondary:
- E2 already has the seam — `Everything::API::nodes` (base) + `users`/`e2nodes`/`writeups`/… subclasses with `node_type` + `CREATE_ALLOWED`, and the base's `create` calling `node_new` / `can_create_type` / `translate_create_params`. Those three are **proto-delegation stubs**; make them real model methods.
- Recommendation: **keep per-type API endpoints over the shared base, gut them to thin adapters, put all type-specific logic in the model.** Request contracts genuinely differ by type (category→maintainer, writeup→parent+writeuptype, e2node→just a title), so per-type surfaces stay explicit/evolvable. A generic `/api/node/create` *dispatcher* (resolve type → `Node::<type>->create`) is a fine later addition for the one real "create any type" client (the `CreateNode` admin tool) — but it should be a thin shim over the same model creators, never the home of per-type rules.
- Anti-pattern to avoid: pushing `category`-knows-about-`maintainer` logic into a controller, generic *or* per-type. That's the layer violation; it's just less visible in a per-type controller.

### Migration path
1. *(now)* `/api/category/create` with the rule in the controller — tested, correct, interim.
2. *(ORM/domain work)* introduce `Node::category->create`, move the maintainer rule + the `category_create` hook into it, repoint the controller, retire the hook.
3. Repeat per type as the domain layer matures (writeup/e2node already carry controller-level logic wanting this).
4. Optionally add the generic `/api/node/create` dispatcher once a couple of model creators exist.

This is a Path-1-flavored change (modernize the domain layer in place) — `Node::<type>->create` is the right home now that persistence stays on NodeBase. **Status 2026-12-26 (#4688):** started. No maintenance hook reads the request any more, and what a room, podcast, node forward, database table or discussion needs when it's made is in its class's `created($user)`, which `/api/node/create`, the clone button and `/api/debatecomments` call after `insertNode`. **2026-12-29:** what every save or delete of an e2node, writeup, draft or node forward needs is in its class too (`on_insert`, `on_save`, `on_delete`), and `Everything::Delegation` is gone. `NodeBase` calls them, so it doesn't matter who saves. `API::category::create` still holds the maintainer rule.

### Moving a type's logic out of `Application.pm`

✅ **Done 2026-12-29.** It had 9,200 lines, and has about 90: `node_by_id`, `node_by_name` and `get_blessed_node`.
The rules it went by, which still hold for new code:

- What asks about one node or changes it is an ordinary method on its class: `$room->admits($user)`,
  `$user->change_room($room_id)`. The thing being changed owns the method, so moving someone between rooms is
  the user's.
- What isn't about one node (every room, or "outside", which has no node) is a class method:
  `Everything::Node::room->delete_unused`. `DB`, `APP` and `CONF` work on the class too.
- Methods take node objects or ids, never rows. Code that has a row makes an object of it with
  `get_blessed_node`: the object works on the same row, so a change shows in both.
- The old function goes in the same branch, with every caller changed. Nothing forwards to the new one.

| Type | State |
|---|---|
| any node | putting a note on it (`add_note`): ✅ #5072. The notes editors see with it, and the categories it's in: ✅ #5074 |
| room | ✅ #5058. `Everything::RoomAccess` went into the class too. Setting its topic: ✅ #5077 |
| draft | who may read and edit one, and the e2node it's attached to: ✅ #5067. Publishing and republishing: ✅ #5069. Deleting one is still in the API |
| writeuptype | who may choose it: ✅ #5069 |
| writeup | who hears that it's published: ✅ #5069. Going back to drafts, insuring, whether it takes votes, New Writeups: ✅ #5072. Casting, removing and recounting votes and C!s: ✅ #5073 |
| e2node | its order, and what's recorded when that changes: ✅ #5071. Putting its group right (`repair`), being a maintenance e2node: ✅ #5074 |
| category | who may add to it, and the place of each entry: ✅ #5074 |
| usergroup | all its members, what's posted to it, whether only admins manage it: ✅ #5074 |
| discussion (debate, debatecomment) | all its replies, and telling members about new ones: ✅ #5074 |
| user | whether they may publish, and as whom: ✅ #5069. What New Writeups lists for them: ✅ #5072. Their level, the day's votes and C!s, and giving or taking XP, GP, votes, C!s, sanctity and karma: ✅ #5073. Nodeshells, the Usergroup Writeups nodelet, whether they want a notification: ✅ #5074. Suspensions, Node Forbiddance, cloaking, last-seen, email changes, bookmarks, ignored members: ✅ #5075. Passwords, the links that set one, and signing up: ✅ #5076 (how one is stored is in `Everything::Password`). Being borged, wearing a costume, sanctifying: ✅ #5077. Sending a message: ✅ #5078. The notifications they're shown, and dismissing one: ✅ #5079. What a name or an email address may be at sign-up: ✅ |
| chat commands (`/msg`, `/borg`), and what's said in a room | not a node type: ✅ `Everything::Chat`, #5077 |
| notification | ✅ sending one, who may see each kind, its text: #5079. The words are in `Everything::Notifications` |
| private messages: the inbox, what was sent, archiving, deleting | not a node type: ✅ `Everything::Messages`, #5078. Sending to a usergroup is in its class |
| searching titles, and the words that are kept for it | not a node type: ✅ `Everything::Search`, #5082 |
| the sitemap | not a node type: ✅ `Everything::Sitemap`, #5085 |
| who else is here (Other Users) | not a node type: ✅ `Everything::OtherUsers`, #5090. Which rooms someone may enter is in the room class |
| the security log: writing it, and what the Security Monitor lists | not a node type: ✅ `Everything::SecurityLog` |
| the address a request comes from, and the IP blacklist | not a node type: ✅ `Everything::ClientAddress` |
| settings: how they're written, reading and saving them | users and setting nodes, by row or by title: ✅ `Everything::Settings`. The object has `VARS` and `set_vars` |
| whether someone may read a node, given only its id | ✅ `$user->may_read` |
| logs, and reporting errors | not a node type: ✅ `Everything::Log` |
| the email the site sends | not a node type: ✅ `Everything::Mail` |
| the HTML members write: what they may use, paragraphs, tables, escaping | not a node type: ✅ `Everything::Markup` |
| merit | not a node type: ✅ `Everything::Merit` |
| where stylesheets and scripts are | not a node type: ✅ `Everything::Assets` |
| what a title may have in it | every node: ✅ `clean_title` |
| the notelet | not a node type: ✅ `Everything::Notelet` |
| what React is given to draw a page | not a node type: ✅ `Everything::PageState`, #4257. The files a page is made of: ✅ `Everything::SourceMap`. A page's name: ✅ `Everything::Node::superdoc`. What's above a node's text: ✅ its class (`page_header`) |
| the poll that's open, and how somebody voted | ✅ `Everything::Node::e2poll` |
| the addresses of nodes, `[links]` | the address: ✅ every node (`path`, `canonical_url`); the rest ✅ `Everything::Links` |
| dates: as they are in the database, as ISO 8601, in words | not a node type: ✅ `Everything::Dates` |
| the Atom feeds | not a node type: ✅ `Everything::AtomFeed`, #5089 |
| a node's parameters, and whether it can be bookmarked or cooled | ✅ `Everything::Node` (`parameter`, `set_parameter`, `remove_parameter`, `allows`), with the rules in `Everything::Parameters`; a usergroup's owner and archive in its class, #5088 |

**The shortcuts `use Everything` exports.** `Everything.pm` used to export about 45 functions that only passed
their arguments to `$DB` or `$APP`. What's left (#5061) is `getNode`, `getNodeById`, `getId` and `getType`,
plus `printErr` by its full name. New code calls
`$DB`/`$APP` or, better, the node object; the callers change as each file is next opened, and a shortcut goes
with its last one.

**Who the user is.** Everything asks the object (#5063, #5065). `$APP->isAdmin`, `isEditor`, `isChanop`,
`isDeveloper`, `isClientDeveloper` and `inUsergroup` are gone, with their `'nogods'` argument, which was two
questions in one function:

- `$user->has_role('chanop')`: may they act as one? Admins have every role; the guest account has none. It takes
  `admin`, `editor`, `chanop`, `developer`, `clientdev`, `sheriff` or `publisher` (any other name is an
  error), or a group's node or row, for whatever that group's members may do.
- `$user->in_group('chanops')`: are they a member? Being an admin doesn't count. For badges and lists of who is what.

`is_admin`, `is_editor` and `is_chanop` are short for `has_role`; `is_developer` and `is_clientdev` for `in_group`.
`$user->is_guest` is whether it's the guest account. Whether someone may read a node is asked of them too,
with the node or its id: `$user->may_read($node)`. Under it all are `NodeBase`'s `isGod` and
`isApproved`, which the storage layer needs for who may read and write a node.

### Node deletion: the same split

**Status 2026-12-26 (#4688):** `Node::user->delete` (security log, chat room) and `Node::debatecomment->delete` (the replies) own their cleanup, and the base `delete` runs the e2node, writeup and draft hooks. `delete_draft` and `$KILLA` are unchanged.

**Added 2026-11-22** (#4718). `nukeNode($NODE, $USER)` uses `$USER` twice: `canDeleteNode` checks it against the type's `deleters_user` group, and the tomb records it as `killa_user`. The type-level group can't express "the author may delete their own", so the drafts API checks author-or-admin itself, authorizes the delete as the superuser (`-1`), and passes the real person in a fifth argument, `$KILLA`, only so the tomb names them. That argument has exactly one caller (`API::drafts::delete_draft`).

The right shape is `Node::<type>->delete($actor)`: the class owns who may delete it (a draft: its author or an admin), its own cleanup (a draft's autosave and nodenote rows, which `delete_draft` does by hand today and the generic `/api/nodes/:id/action/delete` skips), and calls `nukeNode` with one actor that is both checked and recorded. When `Node::draft` has that, repoint `delete_draft` at it and drop `$KILLA`. The tests in `t/239_nuke_records_killa.t` that check the API (the right person is recorded; a member still can't delete someone else's draft) carry over; only its `$KILLA` subtest goes. The system deletions (`Everything::Node::room->delete_unused`) keep `-1`.

---

## References

- [docs/schema-and-fixtures.md](schema-and-fixtures.md) — sqitch and schema-migration concerns (the other half of this story)
- [docs/mysql-migration-plan.md](mysql-migration-plan.md) — MySQL 8.4 migration (done, #4226)
- PSGI migration — shipped and live in prod (2026-06-08); plan in git history
- `ecore/Everything/NodeBase.pm` — the persistence layer in question
- `ecore/Everything/Node.pm` and `ecore/Everything/Node/*.pm` — the domain layer (59 subclasses, Dec 2026)
