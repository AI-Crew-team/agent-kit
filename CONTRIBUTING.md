# Contributing

Found a bug? Type `/report-bug` in a session, or write to reports@ai-crew.dev. Say what you typed, what happened and what you expected.

Have an idea or a fix? Write to the same address. Only the AI Crew team can open pull requests here, so describe the change or attach a patch, and we take it from there. You can fork the kit and change your copy as you like: it is under the MIT licence.

## For the team

A pull request needs one approval before it can be merged into `main`. Only an owner publishes a release tag, because `agent-kit update` installs the newest one.

1. [Set up a clone](AGENTS.md#set-up-a-clone) and make a branch from `main`, named like `fix/keep-existing-brain`.
2. Keep the change to one thing, and add a test that fails without it.
3. Run the tests your change affects: `bin/tests-affected --non-hooks`. The tests of the hooks run on GitHub, as the check `hook tests` of your pull request. `bin/tests-affected` runs both here. The tests of the Linux packages run on GitHub too, as the check `linux package tests`.
4. Add a line to `CHANGELOG.md` when users will notice the change.
5. Open a [pull request](https://github.com/AI-Crew-team/agent-kit/pulls) into `main` that says what changed and how you tested it.

Commit messages look like `fix(install): keep an existing brain`.

Send only work you wrote yourself, patches too. It is published under the MIT licence.

## Release

Before the release, a pull request gives `CHANGELOG.md` a `## vX.Y.Z` section on top and leaves no text under `## Unreleased`. Then an owner types `release vX.Y.Z` to an agent on a Mac, which runs:

1. `bin/release check vX.Y.Z` proves what can be proved without publishing: the rights, the checkout, the version, the `oxlint` and `vue` the suites need, the Homebrew formula, the workflows on `main`, the Windows package and the release gate. Then it makes the local tag.
2. `git push origin vX.Y.Z` publishes the tag. `agent-kit update` installs it from that moment.
3. `bin/release finish vX.Y.Z` waits for the `linux` run, tests the published packages, completes the draft release page, publishes it and tests the README's install commands, Homebrew's among them. It takes its files from the tag, so `main` may move on. A draft gets a newly built Windows zip each time.

The owner approves the publish job on GitHub when the run asks. Both commands keep no state of their own: started again, they look at GitHub and go on. `vX.Y.Z-rcN` is a rehearsal, which publishes no packages and no page.

The release gate counts the suites that GitHub passed on exactly the released commit. `check` starts the workflows `macos` and `linux` on `main`, and the gate waits for both:

- The `macos` run holds every suite and every hook's tests that no list names. A missing or failed one refuses the release. Look at the run, fix the cause or run its failed jobs again, and start `check` again.
- The `linux` run holds the suites of `bin/linux-suites.tsv`, whose result says nothing about a Mac. One without a pass there runs on your Mac.
- The suites of `bin/laptop-suites.tsv` always run on your Mac. The file says why.

The gate prints the path of a file that says where each suite passed, with the link of the GitHub run. `AGENT_KIT_RELEASE_ALL_HERE=1` runs every suite on your Mac, for when GitHub has no Mac to give; `check` then leaves the `macos` run out. Both step 1 and step 2 need it. The push guard refuses a tag push with anything else on its line, so start the agent with the variable set, or run the push yourself in a terminal that has it.

Homebrew needs no pull request at a release: the formula installs only the launcher `homebrew/agent-kit.sh`, which downloads the newest release. When the launcher changed, a pull request before the release points `revision` in `Formula/agent-kit.rb` at the commit on `main` that holds it, and `bin/release check` stops until it does (`bin/check-formula`).
