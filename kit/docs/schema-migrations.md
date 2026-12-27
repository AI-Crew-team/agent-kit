# Schema migrations

During a rollout, old and new code use one schema. The order below is for a deploy that applies migrations before it starts the new code, so old code meets the new schema. Check that yours does. A rename shipped with its code breaks the old version at once, and reverting code never brings lost data back.

So never change a live column in place. Add the new shape, move to it, then remove the old one: expand and contract. Every state between must work for both versions.

## The order, by example

Rename `bookings.seats` to `bookings.places`.

1. **Release 1: add and fill both.** Add `places`, nullable. Every insert and update sets both columns. Reads use `seats`.
2. **Copy, once no old instance runs.** Old code fills only `seats`, so an earlier copy misses rows. `seats` is still the truth, so repair every row that differs, one key range at a time:

   ```sql
   UPDATE bookings SET places = seats
   WHERE id > :last_id AND id <= :batch_end
     AND places IS DISTINCT FROM seats;
   ```

3. **Compare.** Count the rows where the two differ. Go on only at zero.
4. **Release 2: read `places`.** Still fill both. Watch it for a full cycle of jobs and reports.
5. **Release 3: stop filling `seats`.** Its migration first lets `seats` be null or gives it a default, or inserts fail. Take `seats` out of the ORM model too.
6. **Release 4: drop `seats`**, alone.

Up to step 4 you can go back one version freely. From step 5, code that reads `seats` gets stale data, so refill it before you go back further than release 2. After step 6 only a backup has the old column's contents.

A release ships all of the dev branch. Keep each later step out of dev until the release before it is live.

## Other changes

| Change | Safe order |
|---|---|
| Change a type | As a rename: new column, fill both, copy, move reads, drop. |
| Make a column required | Code always fills it, old instances gone, fill the gaps, then add the rule. |
| Split a table | Create the new table, write to both in one transaction, copy, compare, move reads, drop. |
| Add a unique rule | Stop new duplicates in code, clean up old ones, build the unique index without blocking writes, attach the rule. |
| Add a foreign key | Fix orphan rows, add it unvalidated, then validate. |
| Remove a table | Remove every use, release, wait a full job cycle, back up, drop. |

## Locks

- **An addition can block too.** A schema change that waits behind a long query makes later queries wait behind it. Set a short lock timeout (`lock_timeout` in Postgres) and retry.
- **A new required column with no default** breaks inserts from old code. In Postgres a constant default is fast. A volatile one such as `clock_timestamp()` rewrites the table.
- **Constraints in two steps.** In Postgres, add a check or foreign key as `NOT VALID`, then run `VALIDATE CONSTRAINT` in a later transaction. Writes continue during the scan. With a validated `CHECK (places IS NOT NULL)`, `SET NOT NULL` skips its own scan.
- **Indexes on a big table.** Use `CREATE INDEX CONCURRENTLY` in Postgres. It cannot run in a transaction, so give it its own file with the tool's transaction turned off. A failed build leaves an index that `\d <table>` marks `INVALID`. Drop it and build again.
- **Foreign key columns.** Give every one an index, or a delete on the parent and each join scans the child table. Postgres does not make it for you, MySQL's InnoDB does.

## Copying rows

Run the copy as a job, outside user requests and the deploy's migration step. Commit each small key range and pause between them. Keep the last key, so a crash resumes there. A second run must change nothing.

Copy inside one statement, as above. If the program must convert the value, update only where the old column still holds what you read, or you overwrite a newer edit.

## Before a removal

Search what production runs:

```sh
git grep -n -w <old name> origin/<environments.prod.branch>
```

In a review, a hit is a blocker. No hit is not proof. Confirm that the deployed commit is that branch, then check database views and functions, reports, other services, scheduled jobs, ORM mappings and names built at run time.

Running any migration against a production database needs the owner's yes and a backup first, also when it only adds. So do any removal, any rename and any other change to production data.

## Seed data

Invent the people in seeds and fixtures, and make that obvious: addresses at `example.test`, names like `Test User`. Never copy rows from production.

## Going back

Where the tool has down migrations, write one and run it before the merge: up, down, up. Where it has none, recovery is another forward migration. The down of a removal restores the structure without the contents, so the removal is one-way (`kit-docs/blast-radius.md`, section 9).

A small app that can stop for a few minutes may do it in one step: stop, back up, migrate, start. The owner decides that.

## Review checklist

- [ ] Each step ships alone, and old and new code both work at every point.
- [ ] The copy starts after the last old instance is gone, runs in portions and can restart. The two shapes are compared before reads move.
- [ ] No statement holds a long lock on a big table.
- [ ] Every foreign key column has an index, and seeds hold no real or real-looking personal data.
- [ ] The down migration ran, where the tool has them.
- [ ] Nothing in production uses the old name, and the removal has permission and a backup.
