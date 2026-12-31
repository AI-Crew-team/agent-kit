# Skills

A skill is a page of instructions for one job. Type its name to start it, and add words after the name to say what it is about, such as `/interview my plan for the new booking page`.

Skills marked "Yes" also start by themselves when your request fits. The others wait until you type them.

Commands are written `/planning` here. That is what you type in Antigravity, Claude Code and Grok. In Codex you type `$planning`.

The [guide](../guide.md) shows the four steps on one change. A few skills are [missing in some tools](tools.md#gaps). Some commands take more than a name:

| Type | What it does |
|---|---|
| `/planning 12` | `12` is the number of the item in your task list. `/build` and `/playtest` take it too |
| `/build 12 mutation:on` | Also breaks the new code on purpose to see whether the tests notice, for this item only. The project must be set up for it. `mutation:off` turns it off |
| `/planning 12 autoloop:on` | After you approve the goal, build and playtest run without you, up to the merge. It stops when only you can decide. Claude Code and Codex only |
| `/retro release-2026-12-03` | Looks at a release instead of the current session |
| `/fresh-review with codex` | Has a second tool on your computer read the plan too. The plan is sent to that tool's company |

The lists below are made from the kit's own files.

<!-- generated: skills -->

### The four steps

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/scaffold` | Sets up a new project, or prepares one you already have, so the four steps work in it. | No |
| `/planning` | Agrees with you on what to build and writes the goal down. Writes no code. | No |
| `/build` | One agent writes the tests, a second writes the code and a third reviews it. | No |
| `/playtest` | Uses the finished change like a person would, collects proof for each point of the goal and merges when you say so. | No |
| `/release` | Tests everything finished since the last release, puts it live when you say so and checks the live version. | No |

### Small changes and ideas

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/approve-ship` | Takes one change, from a saved plan, a task or a few words, to a pull request that is checked, reviewed and waits for you to merge. Never merges. | No |
| `/auto-ship` | The same, and it also merges the pull request once every check passes. Typing it is your yes to that merge. | No |
| `/idea` | Adds one idea to the project's task list with a size, and goes back to work. | Yes |

### Before there is a project

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/concept` | Tests an idea before you build it: research, the riskiest guess, one cheap experiment and a verdict. | No |
| `/competitors` | Finds who else solves the problem, what they charge and what they leave open. | No |
| `/segment` | Splits the possible users into groups and picks the first one to build for. | No |
| `/value` | Writes down why that group would choose this over what they use now. | No |
| `/prototype` | Builds a one-page prototype people can click, and a script for testing it with friends. | No |

### Talking it through

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/brainstorm` | Talks a topic through in rounds of questions. Writes no files. | No |
| `/interview` | Questions your plan until every important choice is made, and writes the answers down. | No |
| `/clarify` | Gives a written brief to a fresh agent, which finds what two people would understand differently. | No |
| `/handoff` | Writes the session down so that another one can go on from it. | No |
| `/sup` | Says what changed while you were away and what waits for your decision. | No |

### Checking work

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/fresh-review` | Has a plan or proposal read by an agent that did not write it. | No |
| `/adversarial-tester` | Attacks a finished change with new tests and says whether to merge it. Repairs nothing. | No |
| `/clean-code` | Lists code that will be hard to change later and names the fix for each case. Edits nothing. | Yes |
| `/mutation-testing` | Breaks the code on purpose to see whether your tests notice. | Yes |
| `/correct` | Finds mistakes that keep coming back in a project and proposes a check for each. | No |
| `/retro` | Looks back at one hard session or broken release and proposes at most seven fixes. | No |

### While coding

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/diagnosing-bugs` | Finds the proven cause of a bug or a slowdown before anything is changed. | Yes |
| `/tdd` | Writes a failing test first, then the code that makes it pass. | Yes |
| `/domain-modeling` | Settles what the project's words mean and records decisions that are hard to undo. | Yes |
| `/observability` | Adds logs, measurements and alerts that will explain a fault later. | Yes |

### The brain

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/brain-capture` | Saves one thought in the brain's inbox and changes nothing else. | Yes |
| `/brain-triage` | Sorts the inbox. Asks you before a note becomes a rule or a decision. | No |
| `/brain-ask` | Answers a question from your notes and names the file. | No |
| `/brain-lint` | Repairs the index, finds dead links and lists notes that disagree. | No |

### The kit itself

| Command | What it does | Starts by itself |
| --- | --- | --- |
| `/report-bug` | Reports a fault of the kit itself to its team. Shows you the exact mail first and sends nothing without your yes. | No |
| `/check-update` | Checks that an update of the kit arrived in this account and this project. | No |
| `/write-great-skill` | Writes a new skill, or repairs one that starts at the wrong time. | Yes |
| `/writing-for-agents` | Writes or repairs an instructions file that agents ignore or misread. | Yes |

<!-- end generated -->

## Your own names

You can give a skill a second name. Add a line to `~/brain/skill-names.tsv` with the skill's name, a tab and your name, then run `agent-kit update`. The first name keeps working. Second names work in Claude Code only.
