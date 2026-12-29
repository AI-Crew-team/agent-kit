# Contributing

Found a bug? Type `/report-bug` in a session, or write to reports@ai-crew.dev. Say what you typed, what happened and what you expected.

Want to change something? Write to the same address first, so nobody writes code that won't be merged. Then:

1. [Set up a clone](AGENTS.md#set-up-a-clone) and make a branch from `main`, named like `fix/keep-existing-brain`.
2. Keep the change to one thing, and add a test that fails without it.
3. Run the tests your change affects: `bin/tests-affected`.
4. Add a line to `CHANGELOG.md` when users will notice the change.
5. Open a [pull request](https://github.com/AI-Crew-team/agent-kit/pulls) into `main` that says what changed and how you tested it.

Commit messages look like `fix(install): keep an existing brain`.

Send only work you wrote yourself. It is published under the MIT licence.
