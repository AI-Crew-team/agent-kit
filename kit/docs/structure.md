# Folder structure check

One program holds the same folder structure in every project and in every part of a monorepo. It is in `templates/project/structure/`. Copy the whole folder into the project, for example to `scripts/structure/` (then `chmod -R u+w scripts/structure`, because an installed release of the kit is read-only), and call `check-structure.sh` from a commit hook and from CI. It needs Node and git, and nothing from the kit. `/scaffold` copies it to `scripts/structure/` (and lists that folder in `.prettierignore` when the project formats with oxfmt or prettier), puts the call in front of the project's `check` command, sets the profile and writes the baseline. In the private layout the folder is `private/scripts/structure/`, the settings are `private/agent-kit.json` and the baseline is `private/structure-baseline.json`. Only the main worktree holds `private/`, so the call names both files through `$(git rev-parse --path-format=absolute --git-common-dir)/..` and judges the worktree it runs in. All worktrees of a private layout share that one baseline: an `--update-baseline` in one changes it for the others. When the kit's own scripts would push an adapted project's `scripts/` past the limit, `/scaffold` lists those copies in `layout.exclude` as `vendored`.

```sh
bash scripts/structure/check-structure.sh [DIR] [--config FILE] [--baseline FILE] [--base REF] [--update-baseline] [--list]
```

`DIR` is the top of the git repository unless you name another folder. Settings come from `DIR/agent-kit.json` or `--config`. The check does not read `private/agent-kit.json` or `$AGENT_KIT_PROJECT`. The baseline is `structure-baseline.json` beside the settings file.

It reads names, modes and contents from git's index, so it judges what is staged. Untracked files are ignored. Settings and the baseline come from the work tree.

| Exit | Meaning |
|---|---|
| 0 | Nothing new |
| 1 | Findings, one line each: `check-structure: <rule> <path>: <observed>; <allowed>. <remedy>` |
| 2 | The check could not run: bad settings, no git, no Node, an unreadable baseline or an unknown option |

A clean run prints nothing but lines that start with `note:`. `--list` prints every case, marks the baselined ones with `(baseline)`, adds the warnings and exits 0. Only `--update-baseline` writes a file.

To add it by hand in front of a `check` command that is there, wrap that command. As a JSON string holds it: `bash scripts/structure/check-structure.sh && (\n<the command that is there>\n)`. The line break before the closing bracket keeps the wrap closed after a command that ends in a comment. In an existing project a person merges the change request that adopts the check: it changes `check` in `agent-kit.json`.

## What it judges

Source files are chosen by extension, and by the `#!` line when the extension is unknown. JSON, YAML, TOML, Markdown, images and plain text are not source. An executable file with no extension and no `#!` line gets a warning.

Left out of everything: files with a generated marker in the first 10 lines (`Code generated ... DO NOT EDIT`, `@generated`, "automatically generated and should not be edited"), C# `*.g.cs` and `*.g.i.cs`, `node_modules/`, `.venv/`, a Go `vendor/` that holds `modules.txt`, and your exclusions.

| Rule | A finding when |
|---|---|
| `folder-size`, `folder-size-tests` | A folder holds more than 12 source files. Tests and helpers count. Go profiles count production files and `_test.go` files apart |
| `family-name` | A folder is named `misc`, `other`, `others`, `util`, `utils`, `utilities`, `helper`, `helpers`, `common` or `stuff`, or is a numbered partition (`part2`, `batch_3`, `2024`, or siblings such as `tasks1` and `tasks2`). `v1` and `v2` pass |
| `family-depth` | Folders go more than two levels below a family root of the profile. `__tests__`, `testdata` and `fixtures` do not count |
| `module-layer` | In a strict module, something sits beside the layers, the entry file, `__tests__` and the files the profile allows there. In a loose area that already has a layer folder, another folder sits beside the layers |
| `module-entry` | A strict module has no entry file |
| `test-place` | A test file is outside the places its profile allows |
| `no-profile`, `unknown-profile` | A root with source has no profile, or names one that does not exist |
| `unsupported-source` | A language the root's profile does not cover. Shell and HTML pass everywhere |
| `unowned-build` | A build file (`go.mod`, `package.json` and so on) sits in a root whose profile does not accept it |
| `unowned` | Source outside every root |
| `stale-setting` | A `layout.roots` or `layout.exclude` entry matches no tracked file |
| `exclusion-hides-program` | An exclusion other than `vendored` hides an executable file or one with a `#!` line |
| `stale-baseline`, `baseline-growth`, `stale-exception` | See [the baseline](#the-baseline) and [Go exceptions](#go-exceptions) |

No setting changes a limit. The first six rules can be in the baseline. The others cannot.

Not counted for size: resolver files that gqlgen lays out ([below](#gqlgen-resolvers)), numbered files in a folder named `migrations` or below it, route files under `src/pages` of `astro-worker`, and HTML in `assets`. Below `testdata` or `fixtures`, any language and any build file is accepted, and sizes still count.

A family folder with one source file in it is a warning, never a finding. `go-server` and `go-command` (every profile with `goCounts`) give no such warning, because a Go folder is a package.

### gqlgen resolvers

With `layout: follow-schema`, gqlgen writes one resolver file for each schema file, all in one package, and you write the bodies. A project cannot spread them over folders, so under a Go profile they do not count for the size of their folder. A file is one of them when both are true:

- Its name ends in `.resolvers.go`, gqlgen's default.
- One of its first 10 lines is gqlgen's comment `// This file will be automatically regenerated based on the schema, any resolver ...`.

A file with only the name or only the comment counts. So does every resolver file when `gqlgen.yml` sets another `filename_template` or `omit_gqlgen_file_notice: true`. Every other rule still judges the files, and the check for hard-coded values still reads them. Each run prints `note: the size of <folder> leaves out files that gqlgen lays out: <count>.`

If the package already had a size entry or an exception in the baseline, the first run with this rule reports `stale-baseline` or `stale-exception`. Run `--update-baseline` once and commit the baseline. It lowers the number to the files that still count, or drops the entry when 12 or fewer are left. Also remove `layout.exclude` entries that name such files, so that the other rules here judge them again.

## Choose a profile

| Profile | For | Status |
|---|---|---|
| `vue` | A Vue app with strict modules in `src/modules/<area>/{domain,data,ui}` and `index.ts`. `routes.ts` may stand beside them, for lazy routes | proven |
| `astro-worker` | An Astro site with a worker | proven |
| `go-server`, `go-command` | Go with areas in `internal/<area>/{domain,app,adapters}`. CSS and JavaScript pass, for pages embedded with `go:embed` | proven |
| `swift-macos` | A macOS app, areas in `Sources/<Target>/<area>/{domain,data,ui}` | proven |
| `swift-ios`, `swift-shared` | An iPhone or iPad app, or a Swift package several apps share | unproven |
| `android`, `winui`, `gtk4`, `python`, `rust` | Those platforms | unproven |
| `js-service` | A JavaScript or TypeScript service, areas in `src/modules/<area>/{domain,app,adapters}` | proven |
| `scripts` | Tools and scripts, not an app | proven |
| `assets` | Schemas, queries and styles, no program | proven |

Unproven means the import check has not run on a real app. The folder rules hold in full, and the run prints a note.

Test places: `vue` and `astro-worker` want `__tests__/`, or `e2e/`, `tests/` or `test/` directly under the root. `scripts` and `js-service` want a folder below `tests/`, `test/` or `__tests__/`. Swift wants `Tests/` or a folder ending in `Tests` or `UITests`. Android tests stay out of `src/main`. C# tests go below a folder ending in `Tests`. Python tests go below `tests/` or `test/`. Go and Rust leave it to the toolchain.

Client folders usually fit like this: `clients/macos` takes `swift-macos`, `clients/iphone` and `clients/ipad` take `swift-ios`, `clients/android` takes `android`, `clients/windows` takes `winui`, `clients/linux` takes `gtk4`, and `packages/apple` takes `swift-shared`. For a root without one, the check suggests a profile that covers the languages it finds. When none that fits the root does, it names what each one lacks. A root with `.vue` or `.astro` files fits that profile even when its `package.json` does not name the framework. It never picks one for you. `/scaffold` sets a profile when exactly one fits and asks otherwise.

Tauri, Electron and Kotlin Multiplatform have no profile. Give the part one profile and register each foreign child folder in `layout.roots`.

## Roots

A monorepo names a profile per part. A repository without `parts` names `layout.profile`. Using both is an error.

```json
{
  "parts": { "web": { "path": "web", "profile": "vue" } },
  "layout": {
    "roots": [ { "path": "connector/trials", "profile": "scripts" } ],
    "exclude": [ { "path": "web/src/assets/icons", "kind": "generated", "reason": "written by build-icons" } ]
  }
}
```

`layout.roots` gives a nested folder its own profile and takes it from its parent. The deepest root owns a file. Directly under the repository or a part, these folders have a profile without being named: `scripts/` is `scripts`, `docs/` and `contracts/` are `assets`, and a folder that starts with a dot is `scripts`. Register a root at the same path to replace it, which is how code in `docs/` gets the `scripts` profile.

In a repository with `parts`, source files directly in the top folder belong to a `scripts` root that owns only them. Other source outside every root is `unowned`.

Paths are relative to the repository. An absolute path, a `..` or a root named twice ends the run with exit 2.

## Exclude

`layout.exclude` takes a `"path"` (a file or a folder, no pattern), a `"kind"` (`generated`, `vendored` or `fixture`) and a `"reason"`. Exclude what a tool writes or what came from elsewhere. A pile of your own code belongs in the baseline, where it can only shrink.

## The baseline

`structure-baseline.json` records the cases a project had when it adopted the check.

```json
{
  "version": 1,
  "exceptions": [],
  "violations": [
    {"rule":"folder-size","path":"web/src/lib","count":31}
  ]
}
```

Adopt it with `--update-baseline`, on a branch whose base already holds the old files. A new case, or a count above its entry, is a finding. An entry higher than the case, or with no case, is `stale-baseline`. Run `--update-baseline` to lower it.

The check also reads the tree at the merge base of the base branch and `HEAD`, with today's settings. A case may only be as large as it was there. You can rename a pile, split it or move files between piles as long as the total above the limit does not rise. A new file in a growing pile is `baseline-growth`, even if you edited the baseline by hand. `--update-baseline` refuses to write growth.

The base is `--base`, else `base` in `agent-kit.json`, else `origin/<environments.dev.branch>`, else `origin/main`, without `origin/` when there is no such remote. In CI, fetch the full history (`GIT_DEPTH: "0"`, `fetch-depth: 0` or your CI's own setting), or the run exits 2. On your own computer a missing base only prints a note.

You can also rename the folder of a whole part or root, or move a flat repository into a new part. Change the path in the settings in the same change, and the old cases stay old. The check finds the old place from git's renames, so most of the moved files in the folder must come from that one place. New files do not count. When a flat repository becomes a part, a pile that moves somewhere outside that part in the same change counts as new. Move that pile first, in a change of its own, and make the part in the next one.

## Go exceptions

A Go package is one compiler unit, and splitting it is not always right. A person, never the program, adds an exception to the baseline's `exceptions`.

```json
{"path":"server/internal/tasks/domain","reason":"one aggregate","production":30,"tests":23}
```

It covers that exact folder, under a Go profile only. Each ceiling equals the number of files, or 12 when that side is within the limit. More files than the ceiling is a finding. Fewer is `stale-exception`, and `--update-baseline` lowers it. A package that was already over 12 at the base cannot get a higher ceiling than it had, also after a rename, when most of its moved files come from the old folder. In the total above the limit, an excepted package counts at the base like any other case. Today it counts only its files that were in a case at the base, so you can split it, and its exception makes no room for other piles. A folder cannot be both an exception and a size violation.

## Add a profile

1. Add `profiles/<name>.json`. It holds every field below, and no other.

| Field | Content |
|---|---|
| `name` | The file's name |
| `status` | `proven` or `unproven` |
| `summary` | One sentence |
| `languages` | Accepted languages, besides shell and HTML |
| `builds` | Accepted build file names, `*.csproj` style allowed |
| `modules` | `{path, layers, strict, entry, except}` and optionally `beside`, file names allowed next to a strict entry. `path` is the pattern of an area folder below the root, with `*` for one folder and `**` for any number |
| `familyRoots` | Patterns of the folders where families start |
| `routes` | `{path, extensions, privatePrefix}` for folders whose route files are not counted |
| `fixed` | `{path, packageChain}` for folders whose name a framework fixes |
| `tests` | `{files, below, rootBelow, belowEndsWith, outside}`: a file name expression and the places it may be |
| `goCounts` | Count `_test.go` files apart, and give no one-file family warning |
| `uncounted` | Languages left out of the size rule |

2. Add the name to `tests/structure/profiles.test.sh`: a tree that passes, with a folder of 12 files, and the same folder failing with 13.
3. Start as `unproven`. Run it on a real app, judge every finding, and only then write `proven`.

A new language also needs its extensions in `lib/source.mjs`.
