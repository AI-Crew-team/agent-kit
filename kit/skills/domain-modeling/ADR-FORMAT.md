# Decision record format

An ADR (architecture decision record) keeps the reason for one decision, so that a later reader neither undoes it by accident nor argues it again from the start.

## The test

Write a record only if all three hold:

1. **It is costly to undo.** Reversing it would take real work, such as moving data or changing several parts at once.
2. **It would puzzle an outsider.** Someone who was not there would look at the result and ask why.
3. **Another option lost for a reason.** At least one alternative would have worked, and you can say why it was turned down.

If one is missing, write nothing. A choice nobody would question needs no defence, and one without an alternative was not a decision.

## Where to look

These kinds often pass. Still put each one through the test.

**A reader would "repair" it**
- A departure from what most engineers expect. Weights are stored as text because vets write "about 4 kg", and rounding that once changed a dose.
- A limit from outside that the code cannot show, such as a law, a contract or a promised speed. A found animal stays unlisted until its legal hold ends, even with an adopter waiting.
- An attractive option with a hidden flaw. Matching found pets by photo looks easy, but two black cats look the same to it.

**It fixes the shape of the system**
- The structure of the system or repo, such as one deployable program for all shelters.
- How areas exchange information, such as Care sending events and Adoption never reading its tables.
- Who owns which data, and what is kept out on purpose. The city registry owns chip numbers, and we keep no copy.
- Technology that would take months to replace, such as the database. A date library does not qualify.

## Name and number

One decision per file, at `docs/adr/NNNN-short-name.md`: four digits, then a lower-case name with hyphens. Take the highest number in that folder and add one. Never reuse a number.

Another branch may take the same number. Before you land, run `git ls-tree --name-only <target branch> docs/adr/` with your records folder as the path. If the number is taken, renumber the record that has not landed and every reference to it.

Cite a record as `ADR-0007`. Each folder counts for itself, so outside the root folder name the area too: "Care ADR-0007".

## What to write

Match the records already in the folder, including their headings and where they keep the status. If there are none, use the short form: a title that states the choice, then up to three sentences with the situation, the choice and the reason. Length adds nothing. The reason is what people come back for.

Weak, because it states the choice and no reason:

```markdown
# Database

We use SQLite. It is set up in `db/` and has 14 tables.
```

Repaired:

```markdown
# Each shelter runs its own SQLite file

Night staff must register animals when the rural sites lose their connection, which happens weekly. Each shelter therefore writes to a local SQLite file that syncs when the line returns. We rejected one hosted Postgres because intake would stop during every outage.
```

Add a part only when someone will need it: the rejected options in detail if they will be proposed again, or an effect the reader would not expect, such as "two shelters can show different counts for an hour".

## Status

In the short form, leave the status out until it matters. A record without one is accepted. When you need it, put `status:` in the frontmatter.

- `proposed`: written down, but the owner has not decided. Nobody builds on it yet.
- `accepted`: in force.
- `deprecated`: no longer followed, and nothing took its place.
- `superseded by ADR-NNNN`: a newer record decides the same question.

## Changing a record

Keep the reasoning of an accepted record as it was, even when it turned out wrong. It shows what was known then. A typo or a dead link may be fixed in place.

To change the decision, write a new record that says what is different now and links to the old one. In the old record, change only the status to `superseded by ADR-NNNN` and link to the new one. A `proposed` record may be edited until it is accepted.
