# Comment limit for ESLint

`comment-limit.js` is an ESLint rule that reports every comment except four kinds: a license header, `prettier-ignore`, a comment that holds a link to an issue or a spec, and a doc comment on an exported declaration. A suppression comment (`eslint-disable`, `@ts-ignore`, `@ts-expect-error`, `@ts-nocheck`) is never allowed, even with a link. The message tells the author to rename, extract or type the code so it needs no prose.

Why: an agent copies what the codebase already does. A comment that explains a workaround becomes the pattern, and the next change adds another one. The rule makes the comment itself a lint error. `kit-bin/doctor --project` runs `project-checks/comment-limit.sh`, which fails until the project's ESLint config sets a rule whose id ends in `comment-limit` to `error`.

## Wire it in

1. Copy `comment-limit.js` into the project, for example `eslint-rules/comment-limit.js`. The file holds no comment on purpose: the rule would flag it.
2. Register it as a local plugin rule in `eslint.config.js` and set it to `error`:

```js
import commentLimit from './eslint-rules/comment-limit.js'

export default [
  {
    plugins: { local: { rules: { 'comment-limit': commentLimit } } },
    rules: { 'local/comment-limit': 'error' },
  },
]
```

3. Run the lint. Each hit is a comment to delete, or code to rename so the comment is not needed. Do not add an `eslint-disable` line: the rule reports it too.

## Test it

`comment-limit.test.js` uses ESLint's `RuleTester` with the `typescript-eslint` parser and wires `RuleTester` to vitest. A project on another test runner changes the three lines that set `RuleTester.afterAll`, `describe` and `it`, and a project without TypeScript drops the parser line. Copy it next to the rule and run it with the project's own test command.

## Other linters

This is the ESLint version. There is no oxlint version yet. A project with no ESLint config is skipped by the check, not failed.
