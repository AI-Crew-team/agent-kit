# Changelog

## Unreleased

- **An update brings the new merge script to your projects.** When a kit release changes the script that merges a release, `agent-kit update` opens a merge request with the new one in each project of the hourly merge. It replaces only a copy that nobody edited and never touches your main folder. Before, each session in such a project warned until you copied the script by hand. `kit-bin/projects/refresh-merge-script DIR` does it for one project, and `AGENT_KIT_REFRESH_MERGE_SCRIPT=off` turns it off.
- **`/auto-ship` merges again when you pick it in T3 Code.** T3 Code keeps the command as `$auto-ship`, Claude Code records `/auto-ship`, and the merge check took them for two different messages. So it did not see that you had typed the command, and the run stopped at a finished change request.
- **`/build` runs on the middle model** (Sonnet in Claude Code): it only coordinates, and its helpers and reviewers keep their own models. A thread opened in T3 Code and the autoloop choose it for you, `/playtest` stays on the strong model, and a `/build` you type on a stronger model asks first. In Codex, `/build` now names the model and effort of each helper.
- The manual tester runs on the middle model instead of the strong one.
- **A new computer asks how steps hand over in T3 Code before work starts.** While `thread_handoff` is neither `true` nor `false`, `/planning`, `/build` and `/playtest` ask you once in T3 Code, before any work, and store your answer. Before, a finished step printed a command to type and did not say that a setting was missing. `kit-bin/stages/thread-handoff --set true` or `--set false` sets it by hand and keeps your other settings. `agent-kit check` warns while it is undecided.
- **Agents remove their temporary files without asking.** Before, a refused `rm -r` named no other way, so agents took it for your no and asked each time. A new hook, `temp-rm`, keeps the refusal and adds the exact `scratch-clean` command when every target is a temporary path, or `sweep --landed` for a clean finished worktree. It says nothing about real files. `AGENT_KIT_TEMP_RM=off` turns it off.
- **One permission is wider.** The Claude Code settings get one allow rule: the plain call `<kit>/bin/stages/scratch-clean PATH...` runs without asking. With a variable set in front, a redirect or a further command, Claude Code still asks. In the rules, your yes is now needed for a process the agent did not start, your files and anything of unknown origin, not for temporary things the work itself made.
- Fix: `scratch-clean` took everything under `TMPDIR` for temporary, also when that was your home folder or a project. A `TMPDIR` outside the system's temp folders now counts only when its name says so (`tmp`, `.tmp`, `temp`), and never when it is the home folder or above it. By hand, if yours has another name: rename it, or `scratch-clean` refuses what is in it.
- Fix: `scratch-clean` deleted a repository in a temporary folder that had commits or a stash and no remote. It now moves it to the holding folder for 3 days, like one with unpushed commits, a bare one too. The same goes for one that git cannot read, for a submodule you took out, and for a scratchpad that is a repository itself; and a `GIT_DIR` that a git hook sets no longer makes it look at another repository. A link named with a slash at its end now goes as the link; before, the folder it points to went.
- By hand: nothing else beyond the update. Codex needs no new trust, because the guard's command is unchanged. A session that is already running keeps the old settings until you restart it.
- `kit/README.md` names `refresh-merge-script` in its folder map.
- `doctor` no longer reports the test of the Lanify reminder as failed when the kit lies behind a symbolic link, such as in a Mac's temporary folder.
- **The code checks accept a name that Vue already compares with its declaration.** `emit('clear')` in the script or the template, `$emit('clear')` in the template and `const bar = useTemplateRef('bar')` are no longer hard-coded values where `vue-tsc` fails on a misspelt name. Only the first argument is let through, and only in a TypeScript component. An `emit` of something else, a declaration that takes any string or is imported, and every further argument stay findings. The README in `kit/templates/project/lint/` has the list.
- **The code checks read tracked files in `build`, `dist`, `coverage`, `vendor`, `.output` and `.nuxt`.** They skipped every folder with such a name in silence, also when a person wrote the files. Now they skip there only what git does not track, and dependencies (`node_modules`, a Go `vendor` folder with its `modules.txt`). The output names what was skipped, files that the oxlint config ignores among it. The project check `code-literals` counts the same files.
- By hand, in a project that runs the code checks: copy `kit/templates/project/lint/` over its copy again and run `node scripts/lint/code-checks.mjs literals . --update-baseline`, and the same with `vue-template`. If it refuses because files that were skipped now bring cases, name the values, exclude the folder in `agent-kit.json`, or adopt the cases in a baseline with a new name, in a change request of its own that a person merges. "Take a newer copy" in the README there has the commands.

## v0.0.7

- **A reminder when a folder is not linked to Lanify.** In a project whose tracker is Lanify, the start of a session in Claude Code, Codex, Grok or Antigravity says in one line how to link the folder, at most once a week, until it is linked or you say no. `AGENT_KIT_LANIFY_REMINDER=off` turns it off. By hand in Codex: after the update, run `/hooks` and trust the new `lanify-reminder` entry.
- **Setup recommends showing your sessions in Lanify.** In a project whose tracker is Lanify, `/scaffold` asks the question with a yes recommended, offers the connect command when the `lanify` program is missing and runs it only after a yes, and says so when the folder is still not linked. The new `kit-bin/host/lanify-sessions` does the steps: `state`, `on`, `no`, `connect`. The hand-over also names "Connect the repository in Lanify". The sourced Lanify files moved to `kit/bin/host/lanify-shared/`.
- The reviewer now blocks a change that adds a hard-coded value or a condition with logic in a Vue template, or that hides one behind a baseline entry, a disable comment or an exclusion. `/clean-code` names both smells, and a global rule asks for named values.
- A project with several parts may have `packages/` at the top, for code its apps share (`packages/apple/` for a Swift package). The sample Vue app keeps its domain test in `domain/__tests__/`. By hand: copy the new `check-layout.sh` to `scripts/`.
- **Your team can share specs and plans.** Setup asks where they live. Private keeps them on your machine, as before. Shared publishes a reviewed spec and plan under `docs/features/`, and the card links to them at a fixed commit. Teammates build from them in their own clones. The files leave the project with the finished work, and the link keeps working. See `kit/docs/feature-docs.md`.
- An existing project switches with `scaffold.sh --feature-docs shared --approvers ID`. Only those two settings change. A project without the setting works as before.
- In a shared project a docs request counts only after a configured person approved that exact commit on GitHub or GitLab. `/build`, `/playtest`, the hourly merge and a merge by hand all check it. No other request can change a shared spec or plan, and finished work lands only after `feature-docs cleanup` checked the card and the slices.
- The Lanify and file trackers can put a spec link on a card without touching the rest of its text, also when somebody wrote a `Spec:` line of their own. `/idea` no longer writes private paths on a card.
- Work landed with an older kit skips these checks. By hand: in a shared project, copy `project-checks/feature-landing.sh` to `scripts/` and run it in CI with the full history.
- By hand: a project with `clients/apple/` runs `git mv clients/apple clients/macos` (or `clients/iphone`, `clients/ipad`), then changes every path to it in `agent-kit.json`, the CI files and the native project. Any project with several parts also copies the new `check-layout.sh` to `scripts/`: its old copy still refuses `clients/macos/`. `project-checks/client-folders.sh` shows what is left, at the start of a session and in `/check-update`. The new `check-layout.sh` refuses `clients/apple/`, `clients/mobile/`, `clients/desktop/` and `clients/native/`, because each client app now has a folder named after exactly its platform. `/scaffold` has the parts `macos`, `iphone` and `ipad` in place of `apple`.
- The safety check of Codex, Grok and Antigravity no longer leaves a small file in the temporary folder when a busy computer cuts it off. That file could hold messages you had typed, readable by your own user only.
- **On GitHub, a merge no longer reports a failure after it worked.** The kit asked `gh` for a field it does not have, so every merge ended with an error and `hold` never worked. The hourly merge now also asks the host again when a merge command fails, and finishes a request that did merge. If the host gives no answer, the next run settles it.
- In a shared project, a slice with a local ID such as `12.1` can merge into the integration branch of its item. It was refused there too.
- Adapting an existing project: the plan now says the hourly merge is on when the project already turned it on. It said off.
- **Merged branches are now deleted,** here and on GitHub or GitLab, on positive proof only: the landing that just merged a branch names it and its commit, or the code host says its request merged into the dev branch, at the branch's commit, after the first cleanup in that repository. Anything else that looks merged stays and is listed by `kit-bin/landing/sweep --landed --dry-run`; `--old-branches` takes it. Only in a project whose `agent-kit.json` names a dev branch. When the settings, the remote's default branch, the code host or the deletion log do not answer, nothing is deleted. Long-lived, protected and unmerged branches, the remote's default, aliases, branches with an open request and branches you bring back after the kit deleted them stay. The remote branch goes only with the host's proof of a merge into the dev branch. Each deletion prints the full commit and the command that brings the branch back, and is logged in `agent-kit/deleted-branches.tsv` in the git folder. `"remove_merged_branches": "none"` in `settings.json` turns it off. New GitLab merge requests into the dev branch ask GitLab to remove the source branch, and the kit's GitHub merge into the dev branch deletes the head branch; a request into any other branch keeps its branch. When `origin` pushes to another repository than it fetches from, no branch is deleted or removed on the host. The host is asked for one list of merged requests and then only about the branches it names, so the number of calls does not grow with your local branches; right after a landing only the landed branch is looked at. A project's own code-host driver needs the `branch NAME` and `merged BASE SINCE` commands (exit 3 for a host without requests), or its branches stay. An answer from the host that is empty, or holds more than one object, counts as no answer, and so does one about protection that names no `protected` yes or no, or a rule without its type. A driver that lists merged requests and then answers `branch NAME` with exit 3 is taken as failing, so every branch stays.
- Checks that wait for each other now run in the order they started. Before, a session that ran many short checks could keep getting the lock back while another waited. A check started by an older kit can still go first.
- The kit can be built as deb, rpm and apk packages for Linux, with everything it needs, gitleaks included. Publishing them is a separate step that needs approval.
- **The secret scan works with gitleaks 8.16,** which Ubuntu and Debian ship. Before, every text bound for Lanify was refused there. Some releases before 8.19 read a text in pieces and can miss a secret, 8.18.4 among them: the scan and `doctor` refuse those and say what to install.
- Fix: a message that cannot be written no longer ends an install, an uninstall or an update halfway. This could happen on a Mac, whose bash 3.2 gives up a write when a signal arrives during it. The line is tried once more, then left out. The same holds for the lines `agent-kit add`, `update` and `remove` print between accounts.
- The stage log works on Fedora, which has no `hostname` command, and the count of later fixes no longer prints warnings with a newer awk.
- **The kit works with jq 1.6,** which Debian 12 ships. The log of check runs is written again and the test of a skill's start works, both used names that jq 1.6 refuses. An empty file or answer no longer counts as a yes there, and a log with several lines is read as a whole: `revert --item` reverts once, not never or twice. A file with more than one JSON object in it is read as damaged where the kit looks for one, so it can no longer pass for a registered safety check. Setting up a project with several parts works with it too.
- Publishing a shared spec or plan works with gitleaks 8.16 too. A scan in which git fails now refuses the files instead of passing them.
- An update no longer stops on git 2.51 and 2.52, which RHEL 10 ships, when an older version's tag has moved. Those releases then fetched no tag at all.
- On Windows with a `shasum` of its own installed, the kit took every file for the same one, so it could not see that you had changed a file. By hand there: when the next update says that a kit file was edited and you did not edit it, move that file away and run the update again.
- A check no longer now and then misses a line that is there. `playtest-verdict` could refuse a finished test record for that reason, most often on Alpine.
- On a Mac set to `en_US.UTF-8`, `playtest-verdict` accepted a row whose icon contradicts its state. It still judged the state itself.
- **The kit works on Alpine and with the newest `cut`.** It called `grep` at a place Alpine does not have, and took an Alpine user without a crontab for an error when it set up the hourly merge. And coreutils 9.11 could make an install or the merge check read a line that is there as missing.
- **The hourly merge finds the test pass of a change that changes the check's own settings,** such as `parts` or a file in `check_inputs`. It was reported as "no recorded local pass" however often the check ran. A change of `check`, `check_passed` or the `check_inputs` list now waits for your "merge", also with green checks on the code host.
- **A check for folder structure, which `/scaffold` now gives a new or adapted project.** It limits a folder to 12 source files, checks names, module layers and test places by the profile of each part, and keeps old cases in a baseline that can only shrink, also after you rename the folder of a whole part or move a flat repository into one, even with a folder renamed on the way. Move piles that go elsewhere in a change of their own first. It needs only Node and git. The project also gets the checks for hard-coded values and Vue templates where it has code they can read; its `check` command runs them first. Setup asks for the profile when none or several fit, adds no check whose tool is missing and says how to add it. `kit/docs/structure.md` has the rules.
- The `folder-structure` project check reports a missing profile in a large repository too. It could count such a project as done.
- Setup gives a Vue or Astro app that does not name its framework in `package.json`, such as a Nuxt one, the profile its files call for. When no profile fits, it says what each one lacks. When a step of adapting fails, nothing is removed or restored: the run lists what it wrote, and the same command goes on from there while those files are unchanged.
- Without a linter, the literals check passes over only the script files the kit ships in its check folders. A script of your own there stops it, as anywhere else.
- A new project on a machine that lacks `go`, a linter, `python3` or the Vue compiler is now finished without the check that needs it, as an adapted one is. The hand-over names what is missing and the step that adds the check. Only a missing tool leaves a check out: a check that fails or is killed stops `/scaffold` with the check and the reason, before the first commit of a new project, and the same command finishes once the cause is gone.
- A tool counts as installed only when it answers its version call, so a version manager's shim with no version set no longer stops `/scaffold`.
- A `code_checks.literals.linter` command written with a path that does not exist stops the run. It was taken for a missing tool and the check was left out.
- A check call on the line after `test -f x || exit 1` counts again. It was read as standing behind that `||`.
- In a YAML file the lines of one block (`run: |`) are read as one script: a check call behind an `exit` or `exec` on an earlier line of the block no longer counts.
- A Vue compiler that is installed and unusable stops the run instead of counting as missing, and a `go`, `python3` or linter that fails shows what it wrote rather than `EPIPE`.
- A check call that is never reached (after `||` in the same list, or after an `exit` or `exec` that always runs) no longer counts, in the project checks and in `/scaffold`.
- Adapting now refuses, before it writes anything, a symbolic link in the way of a file it writes and an ignore rule that would keep one of the kit's files out of its commit. A left-out check is named again on later runs, and a Swift project without `python3` is adapted without the literals check.
- Adapting no longer writes through a link at its state file's temporary copy or at git's exclude file, and no longer overwrites a `private/scaffold-answers.json` of yours. The answers file may be that very file. A commit hook file that is a link is left as it is.
- Adapting refuses a file where it needs a folder, such as a file named `scripts`, before it writes. Any failure after the first write now ends with the list of written files and the way to go on, a plain `mkdir` or `git` error too.
- Adapting no longer commits your untracked files when git is set to hide them (`status.showUntrackedFiles no`). The commit takes files by name: the ones the run wrote and the ones the mutation tool's install changed.
- The commands `/scaffold` prints, to go back to your branch and to compare a script with the kit's, can be pasted as they are, also with a `$` or a space in a name.
- Adapting no longer takes a mention of a check for a call, and the project checks no longer count a call whose failure `if`, `while`, `until` or `!` drops. The printed step to add a call works as written, a second run repeats the findings still open, and a person merges the change request that adopts the checks.
- **A project can now fail on hard-coded values and on logic in Vue templates.** `lint/literals/` holds an ESLint rule (oxlint loads it too) that reports values and text written in code and tests, and `lint/vue/template-check.mjs` reports conditions, text and values written in a Vue template. One command, `node lint/code-checks.mjs literals` or `vue-template`, runs them with the project's own oxlint or ESLint, also reads Python, shell, Go and Swift, and keeps a baseline that can only go down. Nothing fails in your project until you adopt them. Names that a tool reads from the source (`require`, `vi.mock`, `__all__`, gettext messages, `v-t`) are left alone, and changing the quotes of a string is no new case. A check whose failure is thrown away (a pipe, a GitHub step or job with `continue-on-error`) counts as not run. These checks also read large repositories in full. A new project with analytics gets code that passes both checks. The test of the comment-limit rule left the `lint/` folder that projects copy. See the README in `kit/templates/project/lint/`.
- The hard-coded value check reads Go (with your project's own `go`) and Swift (no Swift tools needed), and names each language it finds and cannot read, such as Rust, Kotlin, Zsh or SQL, instead of passing in silence. Generated Go and Swift files are skipped. A Swift file with a slash that may begin an unfinished regex stops the run, and a script with an unknown extension is counted by its first line. `project-checks/code-literals.sh` now reports any project with source code that does not run it, with or without a `package.json`.
- The hard-coded value check starts `go` only for Go of the project's own. A project without any no longer compiles the kit's copied scanner on each run.
- By hand: give an existing project the folder structure check. Copy `kit/templates/project/structure/` to `scripts/structure/`, add `"layout": {"profile": "..."}` (or a `profile` for each part) to `agent-kit.json`, run `bash scripts/structure/check-structure.sh --update-baseline`, commit the baseline, and make the `check` command, as a JSON string holds it, `bash scripts/structure/check-structure.sh && (\n<the command that is there>\n)`. A person merges that change request: it changes `check` in `agent-kit.json`. `project-checks/code/folder-structure.sh` shows what is left.
- By hand: run the new code checks in a project with JavaScript, TypeScript, Python, shell, Go, Swift or `.vue` files. Copy `kit/templates/project/lint/` to `scripts/lint/`, run `node scripts/lint/code-checks.mjs literals . --update-baseline` (and the same with `vue-template` where there are `.vue` files), commit the baseline files, and make the `check` command `node scripts/lint/code-checks.mjs literals . && (\n<the command that is there>\n)`, written as a JSON string holds it, with the other call chained the same way. CI needs the full history. In an existing project a person merges that change request: it changes `check` in `agent-kit.json`. In a copy made before this version, delete `eslint/comment-limit.test.js`. `project-checks/code/code-literals.sh` and `project-checks/code/vue-template.sh` report a project that does not run them.
- The new code checks and their notes name no code host.
- The `lint/` folder that a project copies has no finding of its own under the default rules of oxlint.
- On a Mac with the system's bash (3.2), the CI file `/scaffold` wrote had extra double quotes around the branch names and the tag filter, and `scripts/pipeline.sh` added them to the check command of a project with parts. `/scaffold` keeps a file that is there, so mend it by hand: compare the branch names and the tag filter in the CI file and take the extra quotes out, and copy the kit's new `pipeline.sh` over `scripts/pipeline.sh`.

## v0.0.6

- **`agent-kit accounts` shows what is connected and what is not,** with the path and tool of each folder. A bare `agent-kit` names the folders too, instead of counting them.
- **`agent-kit ignore FOLDER`** hides a folder you leave out on purpose. `agent-kit ignore` lists the hidden ones and `agent-kit ignore --undo FOLDER` shows one again.
- **`agent-kit lanify` works again with the Lanify connector.** The connector now stores its token together with the server it is for, and the kit sent both as the token, so Lanify refused it. The kit sends the token alone, and only to that server.
- **`/scaffold` makes a web app with analytics again on pnpm 11.** pnpm stopped at the install script of `core-js`, which comes with PostHog. The new project now records that this script stays off.
- Everything in the kit is under the MIT licence. 22 skills and 8 agents still said "own licence, not shared".
- The docs and messages are written for the public repository: no GitHub sign-in is needed, and one line installs the kit on Linux.
- The skill check lets a shared skill link to the kit's repository, explain "change request" by two examples, and lets `scaffold` name the code hosts it offers.
- Two runs of the `command-guard` tests at the same time no longer fail each other.

## v0.0.5

- **The kit finds the accounts you already have.** The first start lists every settings folder your tools use, such as `~/.claude`, `~/.claude-work` and `~/.codex`. It no longer makes empty folders next to them. A folder you add stays where it is, with your login, sessions, settings and rules.
- **`agent-kit add` without a name** shows the folders that are no account yet. `agent-kit` and `agent-kit accounts` say how many there are.
- `AGENT_KIT_TOOLS` now adds every folder a named tool uses. A tool with no folder gets a new account, as before.
- Without a terminal, setup prints the folders it found and the command that adds each.
- One account that can't be added no longer stops the others.
- Running the install script again moves the download to the newest version before setup starts.
- The tests, checks and tools the kit is developed with are in this repository now. `AGENTS.md` says how to work on it.
- Connecting Lanify on a Mac no longer refuses the token you type.
- `scratch-clean` removes temp folders that hold read-only folders, such as a copy of an installed kit. It left them for good before.
- The docs link to what they tell you to get: the Windows package, the repository, the tools and the pages on security and contributing. Text about an old export is gone.

## v0.0.4

- **Windows, as an experiment.** A package with `install.ps1` sets the kit up for one user in PowerShell, without WSL or administrator rights. Codex, Claude Code and Grok can be set up. Antigravity can't yet. [Tools](docs/reference/tools.md#windows) lists what is missing.
- **`agent-kit inspect NAME`** shows an account's folder and what to type into T3 Code. `agent-kit accounts` no longer starts the setup on a new computer.
- **`/report-bug`** collects a report about the kit, removes passwords and names it recognises, and shows you the exact mail. Nothing is sent before you say yes. Until the report service runs, it saves the mail for you to send yourself.
- **`/approve-ship` and `/auto-ship` share one way of working** and are now in Codex, Grok and Antigravity too. They can start from a saved plan. One agent writes the tests, another the code, and Opus and Sol review it. They never swap a named model in silence.
- `/approve-ship` marks its pull request with the label `wait-for-owner`, so automatic merging leaves it to you.
- **Your "merge" covers the commit you were shown.** A commit added after that needs a new "merge". This closes a known limit of v0.0.1.
- An agent can push a new tag only after you ask for the release. This closes another known limit of v0.0.1.
- The task files of a merged change are cleaned up. They stay in a holding folder for 30 days, and `/release` lists docs that no longer match the code.
- In T3 Code a finished step can open the thread for the next step. It is off until you turn it on.

Known limits:

- Windows was tested on a GitHub test computer, not yet on a real desktop with T3 Code.
- On Windows an agent can't merge, also not after your "merge". Merge on the website of your code host.
- `/report-bug` can't send by itself yet. It saves the mail as a file for you to send.

## v0.0.3

- `agent-kit` says when a newer version is out, above the list of accounts, for every tool.
- The message at the start of a Claude Code session suggests `agent-kit update`.

## v0.0.2

- Choose accounts and tools from a list with the arrow keys or `j` and `k`, and type to filter it. You no longer type numbers.

## v0.0.1

The first version, for internal testing on Mac and Linux.

- Works with Claude Code, Codex and Grok. Antigravity is included, but we have not tested it in a real session.
- Brings the brain, the skills, the four steps from idea to release, and the refusals.
- Tried on Linux from a local copy: install with the script, update and remove. The Homebrew install is new.

Known limits:

- The merge check trusts the session files your coding tool writes.
- After you type "merge", `gh pr merge` merges whatever the pull request holds at that moment, also a commit made after the review.
- Nothing checks that you asked for a tag before an agent pushes one.
- The refusals stop accidents. An agent that runs a script can get around them.
- `/report-bug` does not exist yet. Write to reports@ai-crew.dev.
- A new Vue project with analytics needs pnpm 12. With pnpm 11, `/scaffold` stops with `ERR_PNPM_IGNORED_BUILDS` for `core-js`. Check yours with `pnpm --version`.
- On a Mac, `agent-kit lanify` refuses a token you type. Connect the Mac with the Lanify connector first; then it asks for none.
