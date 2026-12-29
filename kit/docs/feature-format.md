# The shared spec and plan

`docs/features/<id>-<slug>/` holds two files, `spec.md` and `plan.md`, and nothing else. `<id>` is the exact tracker ID. The slug has lowercase letters, digits and dashes. An item keeps its folder when its title changes, and has one folder. `kit-bin/stages/feature-files` checks the format.

Every section below is required. Write `none` in one that has nothing to say. Relative links must point to a file in the same commit. A path of one machine, a private folder or a credential is refused.

## spec.md

Sections: `Goal`, `Scope`, `Decisions`, `Acceptance criteria` (numbered `1.`, `2.`), `Exclusions` and `Manual checks`. It links to `plan.md`.

## plan.md

These lines come before the first section:

| Line | Value |
|---|---|
| `Item:` | the tracker ID, as in the folder name |
| `Size:` | `XS`, `S`, `M`, `L` or `XL` |
| `Parent:` | the parent's ID, or `none` |
| `Integration branch:` | `<type>/<id>-<slug>` |
| `Door:` | `one-way` or `two-way` ([blast radius](blast-radius.md), section 9) |
| `Mutation:` | `on`, `off`, or `default` for the project's setting |
| `After:` | `nothing`, or `<id>[, <id>] (<reason>)` for items that must land first |

Sections:

- `Slices`: `- <id> <brief>` for each slice, or for each child of an XL. More lines of the brief are indented. Each brief has one `After: nothing` or `After: <slice>`.
- `Build order`: each slice ID once, on its own line. A slice comes after the ones its `After:` names.
- `Proof`: the numbered acceptance criteria again, each with a `Proof:` line in the form of [stages.md](stages.md), "What done means".
- `Must not break`: `B1.`, `B2.`, each with a `Proof:` line, or `none (<reason>)`.
- `Release exceptions`: what the release does differently for this item.

## Example

```markdown
# Search

Item: ABC-17
Size: M
Parent: none
Integration branch: feat/ABC-17-search
Door: two-way
Mutation: default
After: nothing

## Slices
- ABC-18 Match a title. After: nothing
  Compare the whole title, without case.
- ABC-19 Show the results. After: ABC-18 (needs matches)

## Build order
1. ABC-18
2. ABC-19

## Proof
1. An exact match returns the document.
Proof: test | search by title | only the exact match appears

## Must not break
B1. Subfolders stay hidden.
Proof: test | search for a nested title | no results appear

## Release exceptions
none
```
