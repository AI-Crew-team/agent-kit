# Feature map

The contract for a project's verification map: the files under `.claude/skills/verify-<app>/features/` that say what the app does and how a run proves it. A session reads the index, picks the feature file that matches the change, and follows it as the recipe.

## The folder

- One `README.md` per verification skill. It is the index: it lists every feature file in the folder, one line each, as a link (`- [To-dos](./todos.md): one sentence`). A feature file that the README does not list does not exist for a reader.
- One file per user-facing feature. A feature file counts as a test file (`test_paths` in the adapter), so only a test author changes it.

## A feature file

Frontmatter first:

- `channel:` is `script` when the driver alone proves the feature, `browser` when a step needs a browser (the Playwright server, `playwright.md`), and `desktop` when only the desktop app can prove a step. The old name `chrome` is read as `browser`.
- `paths:` is a list of globs for the code the feature runs on. `*` matches across folders.

Then an H1, one paragraph, and a `Status:` line under the paragraph. `Status:` says whether a run has proven the recipe: the date, the evidence path, and what did not run. A feature that no run has proved says `Status: not run yet`.

Then these H2 sections, in this order:

1. `Sub-features`
2. `How to get to it (user POV)`: the user's route to the feature, in the user's words.
3. `Driving it with <driver>`: the commands or steps that prove it.
4. `Gotchas`

## Who reads it

- `kit-bin/gates/touched-features` lists the features a change touches, from `channel:` and `paths:`. The orchestrator adds a Done when line for each script feature, and `/playtest` reports each touched feature with its result in the stop block.
- `kit-bin/checks/project-checks`, and so `kit-bin/doctor --project`, runs `project-checks/feature-map.sh`. It fails when the folder has no README, the README does not list a feature file, a feature file lacks `channel:`, `paths:`, the `How to get to it (user POV)` section or the `Status:` line, or its channel is not one of the three names.
- A skill that generates or maintains a verification skill writes and keeps this shape.
