# The schema and the fixtures

**Last verified:** 2026-12-31 (#5219; before that this was the plan for it, `sqitch-migration-plan.md`)

A dev database starts as two things in `db/`:

| | |
|---|---|
| `db/schema/` | The tables, as a [sqitch](https://sqitch.org) project: SQL changes, applied in the order of `sqitch.plan` |
| `db/fixtures/` | The nodes every site starts with, as JSON |

`tools/qareload.pl` makes the database from them when the dev database container starts for the first time: `sqitch deploy`,
then `tools/fixtures.pl load`, then `tools/seeds.pl` (test users and content) and the datastashes.
`./docker/devbuild.sh --db-only` makes it again, from `db/` and `tools/` as they are in your checkout, and stops with the
database's log if it can't. `t/524_fixtures.t` makes one of its own each time it runs.

They replace the nodepack (one XML file for each node, with each table's `CREATE TABLE` in one of them) and `ecoretool`,
which read and wrote it.

## The schema

`baseline` is the tables production had on 2026-12-31. It was compared with production column by column and index by
index, and is the same, but for three tables nothing uses and it leaves out: `mysqlproc`, `rating` and `typeversion`.

### To change a table

In the database container (`docker exec -it e2devdb bash`), or anywhere sqitch is installed:

```bash
cd db/schema
sqitch add add_colour_to_room -n 'Rooms have a colour'
```

That adds a line to `sqitch.plan` and makes three files to fill in:

- `deploy/add_colour_to_room.sql`: the change
- `revert/add_colour_to_room.sql`: how to undo it
- `verify/add_colour_to_room.sql`: a query that fails if it isn't there (`SELECT colour FROM roomdata WHERE FALSE`)

Then `sqitch deploy --verify db:mysql://root@/everything`, and `sqitch status` and `sqitch revert` with the same address.
MySQL can't undo part of a change that alters tables, so give each `ALTER` a change of its own.

Never edit a change that production has. The baseline can't be reverted: that would drop every table.

### Production

Not connected yet. Until it is, production's tables are changed by hand, and a change goes in both places. What's left:

1. **A way to run it there.** The web server image has no sqitch, and shouldn't. It can run from the maintenance job runner
   ([maintenance-jobs.md](maintenance-jobs.md)) or an image of its own.
2. **Its records.** sqitch keeps what it has applied in a database of its own, `sqitch`, which the user it signs in as has to be
   able to make. It also makes a function there (`checkit`), which RDS only allows with
   `log_bin_trust_function_creators` on.
3. **Telling it about the baseline.** `sqitch deploy --log-only --to baseline` records it as applied without running it.
4. **The three unused tables**, in a change that drops them where they are.

Waiting for this: #4225, #4173, #4180, #4184 (settings as JSON) and #4482.

### Why sqitch

It's plain SQL and Perl, with no new language or runtime, and each change has a way back and a check. Atlas (which compares
the schema you have with the one you want) was the other candidate; it needs Go. Flyway and Liquibase need Java.
DBIx::Class::Migration went with DBIx::Class ([orm-migration-plan.md](orm-migration-plan.md)).

## The fixtures

They have production's node ids, because so much code names a node by its id (`Everything::Constants`, `Everything::Configuration`).
**They only make dev databases.** To change one of these nodes in production, change it there too, and see the hydration bundle below.

`db/fixtures/nodes/<nodetype>.json` is a list of nodes in the order of their ids:

```json
 {
  "author_user" : 113,
  "document" : {
   "doctext" : "A quiet corner"
  },
  "node_id" : 545263,
  "roomdata" : {
  },
  "title" : "Valhalla"
 }
```

- The columns of `node` are the node's own; each other table it has a row in is an object.
- A column that's left out has its default. The type comes from the file's name, and `document_id` and the like from `node_id`.
- `vars` in `setting` is an object of settings. Datastashes keep theirs as text.

`db/fixtures/links.json`, `nodegroup.json` and `nodeparam.json` are the rows of those tables, one on each line.

To add a node, or bring one up to date with a dev database, print it and put it in its file:

```bash
docker exec e2devdb perl /var/everything/tools/fixtures.pl show 545263
```

## The hydration bundle

`hydration/hydration_cache.json` is something else: the core nodes each production worker has in memory from its start
([spec/node-cache-architecture.md](spec/node-cache-architecture.md)). It's made from production's database, and goes in the image.
After changing a core node in production, run `ops/hydration-refresh.rb`, which runs `jobs/job_hydration_cache.pl` there and downloads
what it made (through the `nodepack.everything2.com` bucket, whose name is from before), and commit the result.
