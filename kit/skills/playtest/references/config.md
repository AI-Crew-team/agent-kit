# Tune the overview and read its report

Most projects need no tuning file. Add one when the page misses your tests, folds the wrong files or shows them in an unhelpful order.

## The tuning file

The script looks for `.github/pr-review.jsonc` from the folder you run it in. `--config FILE` uses another file. Comments and trailing commas are allowed. A missing file gives the defaults without a message, even one named with `--config`, so check `config.path` in the report if a setting seems to do nothing.

An example for a seed library:

```jsonc
{
  "version": 1,
  "areas": {
    "loans": ["src/loans/**"],
    "migrations": ["db/changes/**"]
  },
  "tests": ["checks/**/*.js"],
  "noise": ["public/catalogue/*.json"],
  "tour": {
    "specDirs": ["briefs"],
    "readingOrder": [
      { "name": "database", "paths": ["db/**"] },
      { "name": "loans", "paths": ["src/loans/**"] },
      { "name": "screens", "paths": ["src/screens/**"] }
    ]
  }
}
```

| Key | Effect | Defaults |
|---|---|---|
| `version` | must be `1`; any other value stops the run | none |
| `areas` | names sensitive files. A tagged file gets a low fact, and its "no changed test" and "no stated reason" entries go up one level | none |
| `tests` | more patterns for test files | added to the defaults |
| `noise` | more patterns for folded files | added to the defaults |
| `tour.specDirs` | folders to search for a spec | replaces `docs`, `specs`, `.scratch`, `contracts` |
| `tour.readingOrder` | named groups in order. The first match wins, and files that match nothing come last | replaces the default order |

Tag few areas. If half the project is sensitive, the raised level says nothing. The name `migrations` has one extra effect: the search for destructive SQL also covers its files.

**Patterns:** `**` crosses folders, `*` stays in one, and `?` and `{a,b}` work. Use only plain text inside the braces. A pattern without `/` is compared with the file name in every folder.

**Spec search:** without `--spec`, the script takes up to 3 Markdown files from the spec folders whose name contains the last part of the branch name (4 characters or more). It reads the current checkout, not the head commit, so passing `--spec` is more reliable.

## Built-in rules

**Order:** contracts and schema, domain, services and data, UI and entry points, configuration and scripts, other. A code file moves to the front when it or its paired test has a high pointer. A paired test follows its code. Tests without a partner come next, folded files last.

**Tests:** anything in a folder named `test`, `tests`, `__tests__`, `spec` or `e2e`, and files named `*.test.*`, `*.spec.*`, `*_test.go`, `*_test.py`, `test_*.py`, `*Test.java`, `*Tests.java`, `*Test.kt`, `*Test.cs` or `*Tests.cs`.

**Pairs:** a test belongs to a changed code file when their names match up to the first dot, ignoring case and the test marker. The test's name may also continue after `-` or `_`: `loan-renewal.test.js` pairs with `loan.js`, unless `loan-renewal.js` changed too. The longest match wins.

**Why was this file folded away?** Its `noise` field in the report gives the reason:

| Reason | Rule |
|---|---|
| `lockfile` | `package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, `Cargo.lock`, `poetry.lock`, `Pipfile.lock`, `uv.lock`, `go.sum`, `composer.lock`, `Gemfile.lock`, `packages.lock.json`, `gradle.lockfile`, `flake.lock` |
| `configured noise` | your `noise` patterns |
| `generated: ORM snapshot` | `meta/*_snapshot.json`, `meta/_journal.json`, `*ModelSnapshot.cs`, `Migrations/*.Designer.cs`, `migration_lock.toml` |
| `generated` | `*.snap`, `__snapshots__/`, `*.min.js`, `*.min.mjs`, `*.min.css`, `*.bundle.js`, `*.js.map`, `*.css.map`, `*.generated.*`, `*.g.cs`, `*.pb.go`; `dist/` and `build/` at the project root only; or a generated-file notice in the first 5 added lines |
| `binary` | git reports a binary file |
| `pure rename` | renamed, with no changed line |
| `formatting only` | equal once whitespace, commas, semicolons, round brackets and the kind of quote are ignored |
| `imports only` | every changed line is an import or blank |
| `generated: minified or bundled` | `.js`, `.mjs`, `.cjs`, `.css`, `.json` or `.svg` with an added line over 1,000 characters, or over 200 on average |
| `generated: large JSON` | 500 or more added lines, except hand-kept files such as `package.json`, `tsconfig*.json`, `openapi*.json`, `manifest.json` and dotfiles |
| `mechanical rename` | every changed word follows from a file rename in the same diff |

No setting takes a file out of these rules. If one hides something that matters, name the file in a chapter description or a file note.

## The report file

`overview-<n>.json`. Fields marked "notes" are missing or empty until the checker accepts the notes.

| Field | Content |
|---|---|
| `kind`, `schemaVersion`, `generatedAt` | `"tour"`, `1`, ISO time |
| `repo` | `owner/name`; null outside the pull request mode |
| `config` | `path` or null, `note` when there is no file, `readingOrder` in use |
| `pr` | `number` (a string outside the pull request mode), `title`, `url`, `author`, `draft`, `base`, `head`, `headSha`, `createdAt`, `additions`, `deletions`, `filesChanged`; null when unknown |
| `door` | only with `--handoff`; see below |
| `intent` | `status` (`spec`, `described`, `title only`, `UNKNOWN`) and `sources[]` of `{ type, source, text }`, strongest first; `type` is `spec`, `description`, `issue`, `commits` or `title`. Issues are read only in the pull request mode |
| `attention` | notes: `level`, `whatHappened`, `why`, `file`, `line`, `side`, `code`; null for a location not given |
| `whatItDoes`, `why`, `points[]`, `fileNotes` | notes |
| `plain` | notes: `{ summary, ideas[] }` or null |
| `explains[]`, `claims[]` | notes: the author's words, with files or a location |
| `unexplained[]` | notes: paths with no stated reason, folded files left out; a test takes its partner's reason |
| `unmatched[]` | notes: quotes with no file behind them |
| `items[]` | facts at first; pointers are added with the notes. See below |
| `chapters[]` | notes: `{ title, description, files }`, with paired tests put in |
| `shape[]`, `diagrams[]`, `showChangeMap` | notes; `showChangeMap` is true unless the notes hide the map |
| `changeMap` | `nodes[]` of `{ path, layer }` and `edges[]` of `{ from, to }`, where `from` uses `to`; or null |
| `order[]`, `orderRule` | `{ path, role, why, pairedWith }`, with `role` `code`, `test` or `noise`; `pairedWith` only on a paired test; and one sentence that states the order |
| `files[]` | `path`, `oldPath`, `status` (`added`, `modified`, `deleted`, `renamed`), `similarity`, `binary`, `additions`, `deletions`, `kind` (`source`, `test`, `noise`, `other`), `noise` (reason or null), `areas[]`, `hunks[]` |
| `files[].hunks[]` | `header`, `context`, `lines[]` of `{ t, s, o, n }`: `t` is `add`, `del` or `ctx`, `s` the text, `o` the old number (not on `add`), `n` the new number (not on `del`) |
| `headText` | path to the whole file at head; null for a saved diff. No entry for a folded, deleted or binary file |
| `headTextSkipped[]` | `{ path, reason }`: unreadable, over 1 MiB, or past 5 MiB in total |

`changeMap` is null when fewer than 3 files remain after folded and deleted ones, when more than 16 remain after tests are dropped, or when no two non-test files import each other. It reads JavaScript, TypeScript, Vue, Svelte and Python imports.

**`items[]`** holds `source`, `kind`, `severity`, `file`, `line` (or null), `text`, and `side` and `why` where they apply.

| `source` | `kind` |
|---|---|
| `fact` | high: `skip-added`, `focus-added`, `test-deleted`, `destructive-sql`. Medium: `assertions-removed`, `dependency-added`. Low: `dependency-changed`, `area`, `blame`. `untested-change` is low, or medium in an area |
| `model` | `look-here`; the pointer's title is in `text` |
| `map` | `unexplained`: medium, or high in an area; no line. A test is left out when its partner is listed |

`blame` comes in range mode only: one for each hunk that removes lines, for the first 10 such hunks in reading order.

**`door`** copies what the handoff recorded. The model writes none of it.

- `item`: `door` (`one-way`, `two-way` or null), `source` (`playtest`, or `guess` from intake), `note`, `date`. A playtest verdict wins over a guess.
- `slices[]`: `slice`, `review` (file name), `door`, `note`, `candidates`. The last is `"none"`, an array of paths, or null when the review has no such line.
- `problems[]`: what could not be read, as text.

A null `door` means that no verdict was found. The page shows it as "not judged". Do not read it as two-way.

## In CI

CI can run `overview.mjs`, which also renders the page, with no model. Upload the HTML as the job's artifact. The page says that the explanation is missing, and the order and the facts still help. The file holds whole source files and the spec, so give the artifact the same access as the repository.
