# Kit docs: index

Detailed docs for agents. In a session this folder is `kit-docs/` in the agent config folder. A skill or agent that needs a file names it at the step that uses it, so open only that one. Use this index when nothing named a file.

People start at the [README](https://github.com/AI-Crew-team/agent-kit#readme) and the [guide](https://github.com/AI-Crew-team/agent-kit/blob/main/docs/guide.md) in the kit's repository instead.

## Work on a change

| Read | When |
|---|---|
| [stages.md](stages.md) | You run or change `/planning`, `/build`, `/playtest` or `/release`. The contract of the four steps; it wins over a skill that is shorter |
| [feature-docs.md](feature-docs.md) | The project shares its specs and plans (`feature_docs: shared`), or you choose whether it should |
| [feature-format.md](feature-format.md) | You write a shared spec and plan |
| [feature-approval.md](feature-approval.md) | You ask for, give or check the approval of a docs request |
| [feature-slices.md](feature-slices.md) | You report a slice of a shared item, or put the slices together |
| [feature-landing.md](feature-landing.md) | A shared item waits to land, or an older kit is in use |
| [finish-line.md](finish-line.md) | You found something outside the change you work on, and must fix, file or note it |
| [blast-radius.md](blast-radius.md) | You judge what a change can damage outside its diff, or whether a revert undoes it (section 9) |
| [schema-migrations.md](schema-migrations.md) | The change alters a database schema that is in use |
| [codebase-design/README.md](codebase-design/README.md) | The change adds a module, moves a duty between modules or alters an interface |
| [codebase-design/DEEPENING.md](codebase-design/DEEPENING.md) | Several thin modules should become one |
| [codebase-design/DESIGN-IT-TWICE.md](codebase-design/DESIGN-IT-TWICE.md) | A costly interface decision is still open after the short comparison |
| [principles/README.md](principles/README.md) | Your step names a principle. Six short files, one decision each |
| [playwright.md](playwright.md) | You try the change in a browser or a desktop app |
| [feature-map.md](feature-map.md) | The project has a `verify-*` skill, and you read or change its feature files |
| [stale-docs.md](stale-docs.md) | `/release` step 11: you look for committed docs that no longer match the code, or carry out the owner's answer |

## Talk to the owner

| Read | When |
|---|---|
| [unslop.md](unslop.md) | Before the first text of a session that a person will read |
| [rounds.md](rounds.md) | You question the owner about a plan |
| [choice-block.md](choice-block.md) | You ask the owner to pick an option |
| [change-requests.md](change-requests.md) | You write the title or text of a change request |
| [ship-workflow.md](ship-workflow.md) | `/approve-ship` or `/auto-ship` runs, or you write the plan file one of them starts from |
| [t3-handoff.md](t3-handoff.md) | A stage ends in T3 Code with `thread_handoff` on, and opens the next stage's thread |
| [slice-worker.md](slice-worker.md) | `kit-bin/slices/slice-run` started you to build one slice |
| [portable-handoff.md](portable-handoff.md) | You pass one task to another tool or a chat outside the project |

## Start other agents

| Read | When |
|---|---|
| [review-bar.md](review-bar.md) | You start a review agent that is not `reviewer` or `adversarial-tester`: its instruction, word for word |
| [tiers.md](tiers.md) | You choose a model for an agent, or change which model a tier means |

## Set up a project

| Read | When |
|---|---|
| [project-adapter.md](project-adapter.md) | You write or read `agent-kit.json`, or a kit command says a key is missing |
| [structure.md](structure.md) | A project holds its folders to the structure check, or `check-structure` reports a finding |
| [check-pipeline.md](check-pipeline.md) | The project's pipeline is its full check, or should become it |
| [code-host-driver.md](code-host-driver.md) | The project's code host has no driver yet, or a `code-host` command fails |
| [digests/README.md](digests/README.md) | `/scaffold` or `/planning` reaches a step that names a digest: the table says which and when |
| [digests/architecture.md](digests/architecture.md) | The layout step, or a plan that adds a service or module |

## Set up or change the kit

| Read | When |
|---|---|
| [bug-reports.md](bug-reports.md) | `/report-bug` runs, or someone asks what a report holds and where it goes |
| [customizing.md](customizing.md) | Someone wants the kit to behave differently, or keeps their own copy of it |
| [new-machine.md](new-machine.md) | You set up a machine, or must find who owns a file in a profile |
| [skill-aliases.md](skill-aliases.md) | The owner wants a second name for a skill |
| [metadata.md](metadata.md) | You add a skill, agent or hook: its `origin`, `licence`, `share` and `tools` fields |
| [skill-lint.md](skill-lint.md) | `check-skill.mjs` or `doctor` reports a skill |
| [budgets.md](budgets.md) | `doctor` says a limit in `budgets.json` is passed |
| [vetting.md](vetting.md) | Before a new tool, skill, plugin or package is adopted |

A new file here gets a line in this index, in the same commit. `bin/public-docs check` names the ones without.
