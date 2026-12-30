---
read_by: [scaffold, planning]
built_from: kit
built: 2026-12-20
---
# Architecture digest

The shape every project from the kit uses. Built from `kit/docs/codebase-design/` and the layout rules of the scaffold skill. Read it only at the layout step of a scaffold, or when a plan adds a service or a module.

## Modules first

Code is split by business area (a module), and the module names match in every part of the product. A product with a server and a web app has the same `tasks` module in both. Inside a module, code is split by layer.

## Server layers

A server module has three layers and one public entry file:

| Layer | Holds | May import |
|---|---|---|
| `domain` | Types, rules and errors of the business | nothing from the project |
| `app` | Use cases, and the ports they need | `domain` |
| `adapters` | The code that reaches outside: database, web handlers, analytics | `app` and `domain` |

The entry file (`tasks.go`, `index.ts`) is the module's public entry. Other modules import only that file, never a layer inside the module.

## Client layers

A client module has three layers under the same rule:

| Layer | Holds |
|---|---|
| `domain` | Types and pure rules |
| `data` | API queries, cache, local storage |
| `ui` | Components, pages and view state |

`ui` imports `data` and `domain`. `data` imports `domain`. `domain` imports nothing from the project.

## The import rule

Imports go inward only: adapters toward app, app toward domain. A layer never imports a layer outside it. The linter of each part enforces this, so a breach fails the check and does not wait for review.

- Go: `depguard` in golangci-lint.
- Web: an import restriction in oxlint.
- Swift and Kotlin: package boundaries. C#: project references. Rust: crate visibility.

A second module needs its own rules in the same files.

## Ports

A port is an interface that a use case needs and an adapter fills. Write a port only when a use case reaches something outside: a database, a network call, the clock, a file. No interface for code that has one implementation and no outside effect. One adapter means a hypothetical seam, two adapters (the real one and a test one) mean a real seam.

A deep module hides a lot of behaviour behind a small interface. When a module only forwards calls, delete it and the callers lose nothing.

## Folders of a product

One repo holds all parts by default, in fixed top-level names: `server/`, `web/`, `site/`, `clients/<platform>/`, `contracts/`, `services/<name>/` for further servers and `packages/` for code several apps share (`packages/apple/` is their Swift package). `clients/<platform>/`: one folder per client app, named after exactly the platform it runs on, for example `macos`, `iphone`, `ipad`, `android` or `windows`. Each part keeps its own build tool and its own `AGENTS.md`. `contracts/` holds the API schema, the design tokens and the event names. A client regenerates its API code from `contracts/` in the pipeline and fails on a difference.

A product with one part gets a flat repo. A part moves to its own repo only when it has its own team, its own access rights, or must be published on its own.

## When to use which choice

- A new business area is a new module, in every part that needs it.
- A new way to reach outside (a second database, a payment provider) is a new adapter, behind the port the use case already has.
- A rule that the business owns (a price, a limit, a status change) goes in `domain`, with a test that needs no database.
- A screen detail goes in `ui`. A query or a cache entry goes in `data`.
- A shared type used by two modules is a sign that one module owns it: move it there and import its entry file.

## Checks

`check-layout.sh` fails on a top-level folder outside the fixed names and on a module named differently between parts. The scaffold writes one ADR for the shape, and the project's `AGENTS.md` carries the import rule.

## Sources

- kit/docs/codebase-design/
- the layout reference of the scaffold skill
