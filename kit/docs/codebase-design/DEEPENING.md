# Deepening: merge thin modules into one

First check in [README.md](README.md) that the modules belong together.

## Sort each dependency

| Category | Covers | Merge and test |
|---|---|---|
| `in-process` | Calculation and memory only | Always safe to merge. Test directly, no adapter. |
| `local-substitutable` | Has a stand-in on your machine: embedded database, temporary file system | Test with it running. The outer interface shows no port. |
| Remote but owned (`ports & adapters`) | Your own service over a network | The module owns the logic and a port. Production uses a network adapter, tests an in-memory one. |
| True external (`mock`) | A third party you do not control | Inject a port. Tests fill it with a mock adapter. |

- A use case may define a port for its database. It stays internal to the module.
- With no stand-in, try a real test instance first. Failing that, treat it as true external.

Sample recommendation for the third category: "Move the arrival rules into `TripPlanner` and give it a `TrafficSource` port. Production fills it over HTTP and tests from memory."

An in-memory adapter works like a small real one: you can read back what you save. A mock returns set answers or records calls. Where possible, run the same contract tests on the in-memory and real adapters, or they drift apart.

## Order of work

The check passes after each step.

1. Write tests at the new interface for results a caller can see. It forwards to the old modules at first, so they pass.
2. Move the implementation behind that entry point.
3. Move callers one at a time.
4. Remove the old modules and their tests. Do not keep both layers.

In the kit's delivery flow (`kit-docs/stages.md`), failing tests come first, and the test author removes the old ones in a commit with the trailer `Tests-removed: <reason>`. Outside it, list the old tests and wait for the owner's yes.

If a later internal change breaks a test, it was looking inside. Rewrite it.
