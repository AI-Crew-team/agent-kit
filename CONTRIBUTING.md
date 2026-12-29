# Contributing

Found a bug? Type `/report-bug` in a session, or write to reports@ai-crew.dev. Say what you typed, what happened and what you expected.

Have an idea or a fix? Write to the same address. Only the AI Crew team can open pull requests here, so describe the change or attach a patch, and we take it from there. You can fork the kit and change your copy as you like: it is under the MIT licence.

## For the team

A pull request needs one approval before it can be merged into `main`. Only an owner publishes a release tag, because `agent-kit update` installs the newest one.

1. [Set up a clone](AGENTS.md#set-up-a-clone) and make a branch from `main`, named like `fix/keep-existing-brain`.
2. Keep the change to one thing, and add a test that fails without it.
3. Run the tests your change affects: `bin/tests-affected`.
4. Add a line to `CHANGELOG.md` when users will notice the change.
5. Open a [pull request](https://github.com/AI-Crew-team/agent-kit/pulls) into `main` that says what changed and how you tested it.

Commit messages look like `fix(install): keep an existing brain`.

Send only work you wrote yourself, patches too. It is published under the MIT licence.
