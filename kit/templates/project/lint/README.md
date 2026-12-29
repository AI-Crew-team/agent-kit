# Lint snippets

`eslint/` holds the comment-limit rule, an ESLint rule that allows only valuable comments (`eslint/README.md`).

`literals/` and `vue/` fail on values written in place. Copy the folders into the project's `lint/` folder. The rule reads JavaScript, TypeScript, JSX and the script part of Vue files; other languages are not covered by it yet.

## `literals/`: the `no-literal-values` rule

Register `literals/plugin.js` in ESLint, or in oxlint under `jsPlugins`, and turn on `house/no-literal-values`.

It fails on numbers, strings, template strings and regular expressions written outside a `const` whose name starts with a capital, on a constant named after its value (`N_10 = 10`), on text a person reads, on JSX text with a letter or digit, and on text written in the JSX attributes `aria-label`, `placeholder`, `title`, `alt` and `label`. Text comes from an i18n key or a named constant.

Allowed where it stands:

- `0`, `1`, `-1`, the empty string, `true`, `false`, `null`
- import and export sources, `import()`, directives such as `"use strict"`
- object, class and interface keys that are not computed
- `typeof x === "..."`
- the title of `describe`, `it`, `test` and `suite`, with their forms such as `.only`, `.each(...)` and `test.step`
- the first argument of `t`, `$t`, `te`, `tm` or `rt`: an i18n key
- TypeScript types and `enum` member values
- other JSX attributes, such as `className` and `type`

Options: `{ "text": false }` allows strings with whitespace again. `{ "keyFunctions": ["tr"] }` replaces the list of i18n functions.

## `vue/template-check.mjs`

```sh
node lint/vue/template-check.mjs [--json] FILE_OR_DIR...
```

Without a path it checks the current folder, leaving out `node_modules`, `dist` and dot folders. It uses the project's own Vue 3 compiler. Exit code 0 is clean, 1 means findings, 2 means it could not check: no compiler, a file that does not parse, a template in another language such as Pug, or a `<template src>` that is not there.

| Finding | Fails on |
|---|---|
| `condition` | logic in `v-if`, `v-else-if` or `v-show`. Allowed: a name, a path (`a.b`, `a?.b`), a call with names or paths as arguments, and one `!` before a name or path |
| `raw-text` | text with a letter or digit in the template, also inside `{{ }}`, `v-text` and `v-html` |
| `raw-attribute` | text written in `aria-label`, `placeholder`, `title`, `alt` or `label` |
| `literal` | any other string or number in a template expression |

Allowed: punctuation and symbols alone, the digits 0 and 1 alone, `0`, `1`, `-1`, `""`, booleans, `null`, i18n keys (also as the argument of a key function in a condition), object keys, and fixed values of other attributes (`type="button"`).
