# Lint snippets

`eslint/` holds the comment-limit rule, an ESLint rule that allows only valuable comments (`eslint/README.md`).

The rest of this folder fails a project on values written in place (`literals`) and on logic in Vue templates (`vue-template`).

## Add the checks to a project

`/scaffold` does this for a new or adapted project that has code the checks can read: it copies the folder to `scripts/lint/`, writes the baselines and puts the calls in the `check` command, behind the folder structure check. In the private layout the folder is `private/scripts/lint/`, and each call names the runner and its baseline through `$(git rev-parse --path-format=absolute --git-common-dir)/..`, the main worktree, because only that one holds `private/`. A check is left out only when a tool it needs is missing (`go`, `python3`, a linter or the Vue compiler; one on `PATH` that does not answer its version call, such as a version manager's shim with no version set, is missing), and the hand-over says how to add it. A tool that is there and fails or is killed stops the run, which names the check and the reason: a new project has no first commit yet, an existing one is not changed any further, and the same command finishes once the cause is gone. To do it by hand:

1. Copy this whole folder to the project's `scripts/lint/` folder. Its `package.json` lets the files load in a CommonJS project too. An installed release of the kit is read-only, and `cp -R` keeps that, so run `chmod -R u+w scripts/lint` after the copy.
2. Have Node 22 or newer, git, `python3` for Python and shell files, and `go` for Go files (Swift needs no tool). The linter is the project's own: oxlint or ESLint with its usual config. `literals` adds its rule by itself, so you edit no linter config.
3. Adopt today's cases, then commit the baseline files:

```sh
node scripts/lint/code-checks.mjs literals --update-baseline
node scripts/lint/code-checks.mjs vue-template --update-baseline
```

4. Run both without options in CI, with the full history (`GIT_DEPTH: 0`, `fetch-depth: 0` or your CI's own setting). To put them in front of a command that is there, such as the `check` of `agent-kit.json`, wrap that command. As a JSON string holds it: `node scripts/lint/code-checks.mjs literals . && (\n<the command that is there>\n)`. In an existing project a person merges the change request that adopts them: it changes `check` in `agent-kit.json`. Without `( )` a later command can hide the failure, and the project checks then report the call as missing.

A project that formats with oxfmt or prettier lists `scripts/lint/` in `.prettierignore`.

The kit's project checks `code-literals` and `vue-template` report a project that does not run them. A call counts in a file that runs things and in the `check` of `agent-kit.json` or `private/agent-kit.json`. A call that cannot fail does not count: one followed, in `check` or a `package.json` script, by another command behind `;` or on a new line, unless the two are chained by `&&` and `( )`; one followed by a pipe or by `||` (also on the next line; `|| exit 1` and other failing exits keep the failure), or by `;` and `exit 0`, `true`, `:`, `echo` or `printf`; a Makefile line with a `-` prefix; one that `echo` or `printf` only prints; one in a CI step or job with `continue-on-error: true`; one in a CI job with `allow_failure: true` of its own (under `rules:` it does not count); and one the shell never reaches: after `||` in the same list, or after an `exit` or `exec` that always runs. In a YAML file the lines of one block (`run: |`) count as one script, so an `exit` on an earlier line of it counts too; separate items of a `script:` list are read one by one. `vue-template` does not apply to a Vue 2 project, nor to one whose templates are all in another language than HTML. A project whose only ESLint config is a `.eslintrc*` file needs oxlint or a flat config before the runner can use it.

```sh
node scripts/lint/code-checks.mjs <literals|vue-template> [ROOT] [--update-baseline] [--list] [--base REF] [--config FILE] [--baseline FILE]
```

Exit code 0 is clean, 1 means findings, 2 means it could not check: no linter, a file the linter did not lint or cannot parse, a linter that fails or gives no report, a bad setting or baseline. `--list` prints every case, marks the baselined ones and exits 0.

## What is read

Every file under `ROOT` that git tracks or would add, for both checks. What git tracks is read whatever its folder is called, because a person may have written it. Exclude checked-in output or copied code with `exclude`.

| Left out | The run says so |
|---|---|
| Dependencies: `node_modules`, and a `vendor` folder with the `modules.txt` that `go mod vendor` writes | `note: 3 dependency file(s) in node_modules were not checked` |
| Files that git does not track in a folder named `dist`, `build`, `coverage`, `.output`, `.nuxt` or `vendor` | `note: 2 file(s) that git does not track in build were not checked: ...` |
| `*.min.js` | `note: 1 minified file(s) were not checked: ...` |
| `*.d.ts` (they hold types), your `exclude` globs, and what git ignores and does not track | no |

A note counts only files the check would have read, and names the first five places.

| Files | `literals` does |
|---|---|
| JavaScript, TypeScript, JSX, the script of `.vue` files | runs the rule in the linter of the nearest folder that has an oxlint or ESLint config; see below for files with none |
| Python (`.py` or a Python shebang) | the same rule; dict literal keys, docstrings and the names listed below are allowed |
| Shell (`.sh` or a `sh` or `bash` shebang) | numbers only |
| Go (`.go`; `testdata` folders and generated files left out) | a scanner on Go's standard library, run with the project's own `go`; see [Go](#go) |
| Swift (`.swift` or a `swift` shebang) | its own scanner, without Swift tools; see [Swift](#swift) |
| Kotlin, Java, Rust, Ruby, PHP, C, C++, Objective-C, C#, Dart, Svelte, Astro, Elixir, Scala, Lua, Zsh, Fish, `.bash` files, Gradle, Metal, Clojure, Solidity, SQL and other code | **not covered** |

A run names each language it found and cannot read, also when it passes: `note: not covered: Rust (3 files)`. The `code-literals` project check names them too. Data, markup, styles and docs are not listed.

`vue-template` reads every `.vue` file.

Files that your ESLint or oxlint config ignores are not checked. The run passes and names them: `note: N file(s) ignored by the linter config were not checked: ...` (the first five).

A script with no config above it is still checked, with only this rule: by an oxlint found anywhere under `ROOT`, else an ESLint, else the one on `PATH` (or your `linter` setting). ESLint without a config reads plain JavaScript only. With no linter at all the run fails and names the files: add oxlint, or list them in `code_checks.literals.exclude`. Only copies of the kit's `lint/` and `structure/` folders are then skipped.

The linter has to be able to read each file it gets. ESLint needs a TypeScript parser in its config for `.ts` files and a Vue parser for `.vue` files, and `eslint.config.ts` must load in Node. Where a folder has both configs, oxlint is used. A script without an extension (a `node` shebang) has to be matched by the ESLint config, or be excluded.

## The baseline

`literals-baseline.json` and `vue-template-baseline.json` in `ROOT` (or the file named with `--baseline`) hold the cases the project had when it adopted a check. A case is its rule and its value or expression. The kind of quotes is not part of it (`'a'`, `"a"` and a template without placeholders are one case), so a formatter changes nothing; a number counts as written. Only the total for each case counts, so moving or renaming a file passes.

- One more case than the baseline allows fails, and the report names the files that grew.
- One less fails too (`stale-baseline`): run `--update-baseline`. It only lowers, removes and moves entries. With anything new it changes nothing.
- The file is compared with its version at the point where your branch left the base (`--base`, else `base` in `agent-kit.json`, else the dev environment's branch, else `origin/main` or `main`). An entry raised or added by hand fails (`baseline-growth`). Without that history you get a note, and exit 2 when `CI` is set.
- On the base branch itself the comparison has nothing to say: run the check on change requests.
- A change that makes more files or values count (a removed `exclude`, `text` turned on, a newer copy of this folder) adds cases that `--update-baseline` refuses. See [Take a newer copy](#take-a-newer-copy).

## Take a newer copy

1. Copy this whole folder over the project's `scripts/lint/` again, then run `chmod -R u+w scripts/lint`.
2. Run `node scripts/lint/code-checks.mjs literals --update-baseline`, and the same with `vue-template`. Cases that the new copy lets through leave the baseline. Commit the baseline files, and you are done.
3. When it refuses, the new copy reads files that the old one skipped, and the output lists their cases. Name the values, or put a folder that nobody in the project writes under `exclude` in `agent-kit.json`. Then run step 2 again.
4. To adopt the rest as old cases, write a baseline under a new name, in a change request with nothing else in it:

```sh
git rm -q literals-baseline.json
node scripts/lint/code-checks.mjs literals --update-baseline --baseline literals-baseline-2.json
git add literals-baseline-2.json
```

Then add `--baseline literals-baseline-2.json` to each call of the check, in `check` of `agent-kit.json` and in CI. The check passes, since the base has no file of that name to compare with. The reviewer sees the baseline as a renamed file whose added lines are the adopted cases, and a person merges the change, because it changes `check`. From that merge on, the new file only goes down.

Writing a new baseline under the old name does not work: `baseline-growth` fails the check.

## Settings

All optional, under `code_checks` in `agent-kit.json`, or the same object in a file given with `--config`. An unknown key or a wrong type fails.

```json
{
  "code_checks": {
    "literals": { "exclude": ["gen/**"], "text": true, "keyFunctions": ["t"], "linter": ["pnpm", "exec", "eslint"] },
    "vue_template": { "exclude": ["gen/**"], "keyFunctions": ["t"] }
  }
}
```

`exclude` takes globs from `ROOT` (`*`, `**`, `?`, `{a,b}`). `text: false` allows strings with whitespace. `keyFunctions` replaces the list of i18n functions (in Python it adds to `_`, `gettext` and `ngettext`). `linter` replaces the command; it is run as oxlint when one of its parts has a file name that starts with `oxlint`, else as ESLint. A bare name that is not on `PATH` counts as a missing tool; a command written with a path that cannot be started is a wrong setting and stops the check.

## Disable comments

Under ESLint they are ignored: the findings show anyway. oxlint cannot be told to ignore them, so there the check reports each `eslint-disable` or `oxlint-disable` comment that is blanket or names `no-literal-values` (rule `disabled`). A block comment is read to its end. The first run of two or more hyphens ends the rule list; an empty list, or one of only commas, is blanket. These never go into a baseline: remove the comment or exclude the file. For oxlint only the `ignorePatterns` of the config itself are kept, not those of a config it `extends`.

## The `no-literal-values` rule

`literals/plugin.js` also works on its own, for example to see findings in the editor: register it in ESLint, or in oxlint under `jsPlugins`, and turn on `house/no-literal-values`.

It fails on numbers, strings, template strings and regular expressions written outside a `const` whose name starts with a capital, on a constant named after its value (`N_10 = 10`), on text a person reads, on JSX text with a letter or digit, and on text written in the JSX attributes `aria-label`, `placeholder`, `title`, `alt` and `label`. Text comes from an i18n key or a named constant.

Allowed where it stands:

- `0`, `1`, `-1`, the empty string, `true`, `false`, `null`
- import and export sources and attributes (`with { type: "json" }`), `import()`, TypeScript `import x = require(...)`, directives such as `"use strict"`
- in a `.vue` file, the event in `emit("clear")` and the name in `useTemplateRef("bar")`, where Vue's type check compares them with their declaration: see [Names that Vue ties to a declaration](#names-that-vue-ties-to-a-declaration)
- names that a tool reads from the source: the model name in `defineModel("open")` (its options are checked); everything in `import.meta.glob(...)`; the first argument of `require`, `vi.mock`, `vi.doMock`, `vi.importActual`, `vi.importMock` and `jest.mock`; the first argument of `new URL(x, import.meta.url)`; the arguments of `toMatchInlineSnapshot` and `toThrowErrorMatchingInlineSnapshot`
- object, class and interface keys that are not computed
- `typeof x === "..."`
- the title of `describe`, `it`, `test` and `suite`, with their forms such as `.only`, `.each(...)` and `test.step`
- the first argument of `t`, `$t`, `te`, `tm` or `rt`: an i18n key. When a ternary chooses the key, what it compares is checked, as are the expressions inside a key template string
- TypeScript types and `enum` member values
- other JSX attributes, such as `className` and `type`

### Names that Vue ties to a declaration

`defineEmits<{ clear: [] }>()` and `ref="bar"` need the plain name, so a constant would only write it twice. Both checks let the name through where `vue-tsc` fails on a misspelt one (tried with 3.4.4), and only there: the first argument, a plain string in quotes, in a component with `<script setup lang="ts">` or `lang="tsx"` (for `$emit`, a plain `<script lang="ts">` too). Run `vue-tsc` in the project; without it nothing compares these names.

| Call | Let through | Still a finding, since a misspelt name passes `vue-tsc` or the function is not Vue's |
|---|---|---|
| `emit("clear")` in script or template | `emit`, or any other name, is a `const` filled by `defineEmits` in that file, with every event named in an object or a list written there, or in a type written in the same script | `defineEmits(NAMES)`, a type that takes any string (`(e: string): void`), an imported type or one built from another (`Record`, `Partial`, `extends`), which the check cannot see into, an `emit` from elsewhere or one that a parameter, `v-for` or slot redefines |
| `$emit("clear")` in the template | the component declares events with `defineEmits`, `defineModel` or the `emits` option | no declaration, or one that does not count for `emit` either |
| `useTemplateRef("bar")` | `const bar = useTemplateRef("bar")` at the top of the script, imported from `vue` under that name, in a component with a `ref="..."` in its template | a type given by hand (`useTemplateRef<HTMLInputElement>("bar")`), a call inside a function, in a composable or under another name |

Every further argument is checked: `emit("change", "open")` reports `"open"`. The list in `defineEmits(["clear"])` is checked too, so declare events as a type.

In Python, as well as the values above that exist there: `__all__` entries, every value in `Literal[...]`, string annotations, and the first argument of `_`, `gettext`, `ngettext` (both messages) and of your `keyFunctions`. An f-string with any literal part is a value. A capitalised name does not cover what is inside a `lambda` body. In shell, a constant statement (`readonly`, `declare -r`, `local -r`, `NAME=value`) allows its own numbers, not those of the next statement on the line.

Options: `{ "text": false }` allows strings with whitespace again. `{ "keyFunctions": ["tr"] }` replaces the list of i18n functions.

## Go

A number, string or rune written outside a `const` is a finding, in `_test.go` files too: format strings, array lengths and the names of table tests included. Allowed where it stands:

- `0`, `1`, `-1` (also `0.0`, `1.0`) and the empty string
- the value of a `const`, of the package or of a function
- import paths and struct tags
- the first argument of `t.Run` and `b.Run`, where `t` or `b` is declared as `*testing.T` or `*testing.B`
- in a package-level `var`, what Go cannot make constant: the elements of a slice, array, map or struct literal (also behind `&`; function bodies and array lengths in them are checked), and literal arguments of `regexp.MustCompile`, `regexp.MustCompilePOSIX` and `errors.New`

`var timeout = 5 * time.Second` is a finding, since it can be a `const`. So is a constant named after its value (`N10 = 10`, `Port8080 = 8080`, `Ten = 10`). A file with a `// Code generated ... DO NOT EDIT.` line before its package clause is skipped. The check needs `go` when there is a Go file to read, and a file that does not parse is exit 2. `literals/literals.go` has `//go:build ignore`, so the project's `go build ./...` does not see it.

## Swift

A number, a string with any literal part (`"\(a):\(b)"` too, `"\(a)"` not) or a regex literal is a finding. Code inside `\( )` is checked. Allowed where it stands:

- `0`, `1`, `-1` (also `0.0`, `1.0`) and the empty string
- the initialiser of a `static let`, and of a `let` at file scope; not the body of a closure in it
- the raw values of `enum` cases
- the title of `@Test` and `@Suite`, not their other arguments
- what Swift requires to be a literal: the arguments of `@available`, `#available`, `#unavailable`, `@objc`, `@backDeployed`, `@_cdecl`, `@_silgen_name`, `#externalMacro`, `#warning` and `#error`, and of `swift`, `compiler` and `canImport` on an `#if` or `#elseif` line
- the first argument of `String(localized:)` and `NSLocalizedString` when it has no whitespace and no `\( )`: an i18n key

`Text("Save")`, a `comment:` text and a `static var` are findings, and so is a constant named after its value (`let n10 = 10`). A string, comment or regex without an end, or brackets that do not match, is exit 2 with the file and line. So is a `/` where an expression begins that is neither a regex, a case path such as `/Action.child`, nor the last thing of its line or argument. A file whose comments before the first code hold a `// @generated` or `// Code generated ... DO NOT EDIT.` line is skipped. The scanner is not a compiler: code it takes the other way than Swift does is reported or stops the run.

## The Vue template check

`vue-template` runs it. It also works on its own:

```sh
node scripts/lint/vue/template-check.mjs [--json] FILE_OR_DIR...
```

In a folder it reads every `.vue` file, but in `dist` and dot folders only those that git tracks, and in `node_modules` none. It names what it left out on stderr.

It uses the project's own Vue 3 compiler, and cannot check a template in another language such as Pug, or a `<template src>` that is not there.

| Finding | Fails on |
|---|---|
| `condition` | logic in `v-if`, `v-else-if` or `v-show`. Allowed: a name, a path (`a.b`, `a?.b`), a call with names or paths as arguments, and one `!` before a name or path |
| `raw-text` | text with a letter or digit in the template, also inside `{{ }}`, `v-text` and `v-html` |
| `raw-attribute` | text written in `aria-label`, `placeholder`, `title`, `alt` or `label` |
| `literal` | any other string or number in a template expression |

In a bound `:class` or `:style` a string that names a style is allowed, as in a static `class`: the value itself, a branch of `? :`, the right side of `&&`, `||` or `??`, an array item and an object value. A string that is compared (`{ on: tab === 'open' }`) or passed to a call is still a `literal`, and so is a number.

Allowed: the event in `emit("clear")` and `$emit("clear")` under the [same conditions as in the script](#names-that-vue-ties-to-a-declaration), punctuation and symbols alone, the digits 0 and 1 alone, `0`, `1`, `-1`, `""`, booleans, `null`, i18n keys (also as the argument of a key function in a condition), the value of `v-t`, object keys, and fixed values of other attributes (`type="button"`).
