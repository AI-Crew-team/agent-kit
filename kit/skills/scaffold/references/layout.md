# Layout

How `scaffold.sh` lays out a project with several parts. A product with one part gets a flat repo, as before. Several parts go in one repo by default. Separate repos fit only a part with its own team, its own access rights, or its own publishing: set `repo_layout` to `per-part`, and the script makes the first part only and tells the person to scaffold the others in their own repos. The answers fields are `parts`, `part_stacks` and `repo_layout` (`scripts/scaffold.sh --help`).

## Folders

Fixed top-level names, so every project reads the same:

- `server/`, `web/`, `site/`: one folder for each part. Several servers go under `services/<name>/`.
- `clients/<platform>/`: one folder per client app, named after exactly the platform it runs on, for example `macos`, `iphone`, `ipad`, `android` or `windows`. The part names are `macos`, `iphone`, `ipad`, `android`, `windows` and `linux`. In [stacks.md](stacks.md), `macos` takes the SwiftUI Mac row, and `iphone` and `ipad` take the SwiftUI iOS row.
- `contracts/`: the API schema (`api/`), the design tokens (`tokens/`) and the event names (`events.json`).
- `packages/`: code that several apps share. `packages/apple/` is the Swift package several Apple apps use. The script writes none.
- `docs/`, `scripts/` and `private/` as in every project, and a root `Taskfile.yml`.

Each part keeps its own build tool and has its own `AGENTS.md`. The root one holds what is common. One `agent-kit.json` at the root has a `parts` map, and its `check` is `bash scripts/check-parts.sh`, which runs the check of every part a change touches. The root `Taskfile.yml` (go-task, Taskfile version 3) has `up`, `check`, `test`, `lint` and `format`, with the same names in every project. The script also writes `docs/adr/0001-project-shape.md`.

## Layers

Read `kit-docs/digests/architecture.md` only when the layout step runs for a product with several parts; it holds the shape below in full.

Code is organised by module (business area) first, with the same module names in every part.

A server module has three layers and one public entry file:

```
server/internal/tasks/
  domain/    Task, its rules and errors. Imports nothing from the project.
  app/       Use cases and the ports they need. Imports domain only.
  adapters/  postgres, graphql, posthog. Import app and domain.
  tasks.go   The module's public entry. Other modules import only this.
```

A client module has `domain` (types and pure rules), `data` (API queries, cache, local storage) and `ui` (components, pages, view state) under `src/modules/<module>/`, with an `index.ts` as the entry. A port is written only when a use case reaches something outside. No interface for code with one implementation and no outside effect.

## Import rule

Imports go inward only. The Go row of [stacks.md](stacks.md) writes a `.golangci.yml` whose `depguard` rules deny what the layers must not import. The Vue row writes an `.oxlintrc.json` whose `no-restricted-imports` overrides do the same. A second module needs its own rules in both files. For other languages: package boundaries for Swift and Kotlin, project references for C#, crate visibility for Rust. The run-time lookup confirms each.

## Checks

- `check-layout.sh` fails on a top-level folder outside the fixed names, a `clients/` folder with a vague name (`apple`, `mobile`, `desktop`, `native`) or a name with anything but lowercase letters, digits and hyphens, and a module named differently between parts. It reads folder names only.
- `check-parts.sh` runs the check of each part a change touches (`--all` runs every part).
- `scripts/audit.sh layout DIR` reports the same shape for an existing project, without changing it.
- The linter of each part enforces the import rule: `golangci-lint run ./...` in `server/` and `pnpm lint` in `web/`.
