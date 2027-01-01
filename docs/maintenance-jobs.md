# One-off maintenance jobs (Fargate + single S3 bucket)

**Last verified:** 2026-12-24

Some maintenance has to run **inside the VPC** (to reach RDS) but we have no direct VPC
access. This facility (#4282) runs a script inside a one-off Fargate task using the
deployed **e2app** image — so the job gets Perl, `$DB`, `Everything::S3`, the ECS task
role, and the same network as the app (RDS-reachable), with no infra changes.

## Shape
- **`cron/run_s3_job.pl`** — the in-container entrypoint. Pulls a script from the
  **single** `CONF->s3->{jobs}` bucket by `E2_JOB_S3_KEY`, logs `key + sha256`, execs
  it (perl/bash per shebang), exits with its status. It only ever reads from that one
  bucket — never a caller-supplied location.
- **`CONF->s3->{jobs}`** — the one bucket (`e2-maintenance-jobs`).
- **`tools/aws/run-fargate-job.sh <script> [KEY=VAL ...]`** — uploads the script to the
  bucket, `aws ecs run-task`s the `e2app-family` task def with a command override + env, in
  the service's subnets/SGs, then polls until the task stops (up to `E2_JOB_TIMEOUT`,
  default 5400 s), prints the end of its log and exits with the job's exit code (75 if it's still
  running when it stops waiting). Override cluster/service/task def/bucket/log group with
  `E2_CLUSTER`, `E2_SERVICE`, `E2_TASKDEF`, `E2_JOBS_BUCKET`, `E2_LOG_GROUP`.

For running an existing `cron/*.pl` script on demand, use `ops/cron-runner.rb --job <name>`
instead (see [cron-sidecar.md](cron-sidecar.md)). Long jobs already in the repo (`jobs/`, baked
into the image) run on `e2heavyjob-family`; see "Jobs in the image" below.

## Usage
```bash
tools/aws/run-fargate-job.sh path/to/some_job.pl FOO=bar
# -> s3://e2-maintenance-jobs/jobs/<ts>-some_job.pl, runs it in a Fargate task,
#    output in /aws/fargate/fargate-app-awslogs, stream e2-fargate/e2app/<task-id>.
```
A job script just needs `use lib qw(/var/everything/ecore /var/libraries/lib/perl5); use Everything; initEverything 'everything';` to get `$DB`/`$APP`, then do its work.

## SQL changes

One-off fixes to production rows go through a **reviewed change file**, not the SQL Prompt. The
prompt sends each statement in its own request, so a transaction can't span them.

1. Look at the rows with the read-only lambda, and count them.
2. Write `tools/sql-changes/<issue>-<what>.sql`. Say how many rows each statement must match:
   ```sql
   -- expect: 6
   DELETE FROM document WHERE document_id IN (1, 2, 3, 4, 5, 6);
   ```
3. Commit it with the rest of the change. The repo is public: use ids, never emails, IPs or
   anything a member wrote.
4. Dry run, then apply:
   ```bash
   tools/aws/run-sql-change.sh tools/sql-changes/3036-retired-types.sql           # changes nothing
   tools/aws/run-sql-change.sh tools/sql-changes/3036-retired-types.sql --apply
   ```

**What it guarantees** (`tools/jobs/run_sql_change.pl`; `t/352_sql_change_job.t`)
- One transaction on one connection. It commits only if every count is exactly as expected; a
  wrong count or an error undoes all of it. A dry run does the same work and rolls back, so it
  briefly locks the same rows.
- With `--apply`, the rows each UPDATE and DELETE matches are first copied to `~/e2-sql-backups`
  (`E2_SQL_BACKUP_DIR`) through the read-only lambda, one JSON row per line. If fewer rows come back
  than expected, nothing runs. There's no automatic restore. The copies can hold private writing:
  delete them once they aren't needed.
- Refused: schema changes (see below), `UPDATE`/`DELETE` without a `WHERE`, more than one table in a statement
  (use a subquery), `LIMIT`, writing `user.lasttime`, inserting accounts, and tables that can't be
  rolled back.
- The log shows statements and counts, never row contents.

**Options in the file**
- `-- backup: key, col` copies only these columns. The first must be a unique number. Required for
  the `user` table (credentials are refused) and for more rows than fit in one copy (50,000 rows or
  about 5 MB).
- `-- batch: 5000` is for one very large UPDATE or DELETE, alone in its file. Each batch commits on
  its own, so a run that stops partway keeps what it finished; `--resume` does the rest. The changed
  rows must stop matching the `WHERE`.

**Cached nodes.** The site doesn't know about rows changed this way. If a node still exists after
the change, end the file with `UPDATE version SET version = version + 1 WHERE version_id IN (...)` so
every worker reloads it. When a change needs the site's own logic (`updateNode`, maintenance, a
decision per row), write a Perl job instead.

## Changes to tables

`tools/aws/run-schema-change.sh` applies `db/schema` with sqitch (`tools/jobs/run_schema_change.pl`):
[schema-and-fixtures.md](schema-and-fixtures.md#production).

## Security model — the bucket IS the perimeter
`run_s3_job.pl` runs **arbitrary code with full DB + AWS (task-role) access**. There is
no handler-side validation (unlike the read-only-query lambda) — the control is **who
can write to the one bucket**:
- **Lock `s3:PutObject` on `e2-maintenance-jobs` to admins only.** That gate is the
  entire security boundary; treat bucket-write like prod shell access.
- The **e2app task role** gets **`s3:GetObject` only** on that bucket.
- Every run logs the key + sha256 it executed (audit trail in CloudWatch).
- Single bucket by design, so the blast radius is one controllable place.

## Infra (in CloudFormation — `cf/everything2-production.json`)
Provisioned as code: `MaintenanceJobsBucket` (`e2-maintenance-jobs` — versioned, public
access blocked, 90-day expiry) plus a read-only `s3:GetObject` grant on it in the
`E2AppS3Policy` managed policy (the e2app task role). Both are deployed.

**The PutObject perimeter:** no service role is granted `s3:PutObject`, so only IAM
principals with broad S3 access (admins, via the launcher's own credentials) can upload
job scripts — that's the control, matching the single-bucket model. For a hard lock you
can optionally add a bucket policy denying `PutObject` except from a named admin role ARN.

## Past jobs

The first job was `tools/jobs/seclog_time_repair.pl` (restored `seclog.seclog_time` from a
PITR copy). It ran once and was removed with the seclog retirement. See
`git log --all -- tools/jobs/seclog_time_repair.pl` for it as an example of the pattern (one
in-VPC script reaching both prod and a temporary restored instance).

## Current jobs

- **`tools/jobs/run_sql_change.pl`** runs a SQL change file; launched by
  `tools/aws/run-sql-change.sh` (see "SQL changes" above).
- **`tools/jobs/tomb_stale_rows.pl`** (#4715) prunes tomb rows that belong to live nodes
  (left behind by old resurrections). A row is deleted only once it's validated as an older
  copy of the live node: same type and createtime, and where both have an edittime, the live
  node's is no older. Rows that don't validate are listed with the reason and left alone. It
  does a dry run that only lists them unless `E2_APPLY=1`; `E2_TOMB_ONLY=<ids>` limits it to
  particular nodes. It never prints stored contents, and running it again finds nothing.
  Covered by `t/236_tomb_stale_rows.t`.
- **`tools/jobs/tomb_strip_credentials.pl`** (#4716, #4724, #4726) removes credentials (`passwd`, `salt`,
  `user_salt`, `validationkey`, `session_id`: NodeBase `%TOMB_NEVER_STORES`) from the tomb
  copies of deleted accounts written before tombstoneNode stopped storing them, along with the
  `_ORIGINAL_VALUES` snapshot some old copies hold (`@TOMB_NEVER_STORES_ANY`), which carries its own
  copy of them. Each copy is written back only after it reads back as exactly the original minus
  those keys; a copy that would still hold a credential field anywhere in its nested data is
  reported and left alone. The email address stays, since a resurrected account resets its
  password by email. Dry run unless
  `E2_APPLY=1`; `E2_TOMB_ONLY=<ids>` limits it. Prints only field names and counts. Covered by
  `t/237_tomb_credentials.t`.
- **`tools/jobs/seclog_subjects.pl`** (#4279) fills in `seclog.seclog_subject` on old security log
  entries. Many places that write to it didn't pass the account or node an entry is about, so
  Security Monitor's Subject column was blank and the name was only in the text. An entry is filled
  in only when its text leads to exactly one node that exists now; the rest are counted by reason
  and left alone (deleted accounts and writeups, mostly). Dry run unless `E2_APPLY=1`;
  `E2_SECLOG_EVENTS=<ids>` limits it to some events and `E2_SECLOG_AFTER=<seclog_id>` to newer
  entries. It writes only that column, only where it's empty, so it can be stopped and run again.
  It prints counts, never entries. Covered by `t/470_seclog_subjects.t`.
- **`tools/jobs/repair_title_search.pl`** (#5084) puts the words titles are searched by in line with the titles, for
  the nodes that were retitled before a new title was indexed, and takes out those of writeups and debate comments,
  which searches don't list (#5122). Run once after #5122 is live.
- **`tools/jobs/repair_e2links.pl`** turns links the editor saved in its own form (`<e2link title="foo">bar</e2link>`)
  into `[foo|bar]`. Dry run unless `E2_APPLY=1`; it prints ids and counts, never texts, and leaves edit times alone.
  Copy the listed rows with the read-only lambda first: it keeps no backup. Covered by `t/493_repair_e2links.t`.
- **`tools/jobs/searchwords_sound_index.pl`** (#5118) adds the index "Near Matches" searches by to a database made before
  it was in the table's definition. The table stays usable meanwhile, and running it again does nothing. On a
  dev site: `docker exec -e E2_APPLY=1 e2devapp perl tools/jobs/searchwords_sound_index.pl`. Covered by `t/516_sound_index.t`.
- **`tools/jobs/repair_writeup_order.pl`** (#5071) puts writeups that went to the top of their e2node because of
  #5070 back in order. It only touches an order that's exactly what that bug made; any other could be an editor's
  choice, so it's listed and left alone. Dry run unless `E2_APPLY=1`. Each e2node it changes is in the security log
  under "Writeup reorderings". Covered by `t/498_repair_writeup_order.t`.

## Jobs in the image (`jobs/`)

These ship in the e2app image, so they run with a command override on `e2heavyjob-family`
(`/usr/bin/perl /var/everything/jobs/<name>.pl [flags]`) rather than through the S3 bucket.
They take command-line flags, which `run-fargate-job.sh` can't pass (it only sets env vars).

- **`jobs/job_backfill_vote_xp.pl`** (#4880) — one-time catch-up giving authors the 1 XP per
  upvote that wasn't awarded while vote XP was off (Dec 2025 until #4865). Dry run by default;
  `--apply` writes (only `user.experience`, via `add_xp`) and records a marker under the
  `vote_xp_backfill` key of the `vote settings` setting so it refuses to apply twice;
  `--from`/`--to` change the UTC window, `--skip=<title>` adds accounts to skip. Covered by
  `t/294_backfill_vote_xp.t`.
- **`jobs/job_reconcile_rep_and_cools.pl`** — rebuilds `node.reputation`, `node.totalvotes`
  and `writeup.cooled` from the `vote`/`coolwriteups` tables through `updateNode`. `--dry-run`
  reports only; idempotent.
- **`jobs/job_hydration_cache.pl`** — makes the workers' bundle of core nodes and uploads it to S3; launched by
  `ops/hydration-refresh.rb` (on `e2cron-family`).
