# Mutation tools

Read the general points and the section of your tool. Versions are those of late December 2026. Before an install, ask the package registry for the current one, not a search result.

## For every tool

- Write the config by hand and skip setup wizards.
- Start with one file. Widen after one good run.
- If a flag is refused, read `--help` or the current docs. Do not change to another tool for that.
- An exclusion comment needs approval first (`SKILL.md`, step 7), and never goes into a project with `agent-kit.json`. Put the reason beside it.
- Delete an output folder only after a yes.
- If a stack has no maintained tool, say so and stop. Do not mutate by hand instead.

## StrykerJS (JavaScript, TypeScript)

Install as dev dependencies: `npm install --save-dev @stryker-mutator/core @stryker-mutator/vitest-runner`, or `@stryker-mutator/jest-runner` for Jest.

`stryker.config.json`:

```json
{
  "testRunner": "vitest",
  "mutate": ["src/links.ts"],
  "reporters": ["clear-text"],
  "ignorePatterns": ["dist", "coverage"]
}
```

- **Run:** `npx stryker run --mutate src/links.ts --reporters clear-text`. A line range is `src/links.ts:10-40`. A range cannot be combined with a glob. `--concurrency 1` gives one worker.
- **Output:** the default reporters include `html`, which writes `reports/mutation/mutation.html`. `json` writes `reports/mutation/mutation.json`. The temporary folder `.stryker-tmp/` is removed after a successful run, so look for it after a failed one.
- **Score:** killed plus timed out, divided by those plus survived plus not covered. The second score leaves out mutants that no test covers. Report the first.
- **Faults:** `<` becomes `<=` and `>=`. `<=` becomes `<` and `>`. A filled string becomes empty, and an empty one gets filler text.
- **Exclude:** `// Stryker disable next-line EqualityOperator: <reason>`. It silences every mutant of that operator on the line, also ones a test can kill. Tell the user which.
- **Tests that kill nothing:** by default the run stops at the first failing test, so a test that would also have killed a mutant gets no credit. Add `--disableBail`. The `clear-text` report then gives a correct `killed <n>` for each test, and `covered <n>` marks one that killed nothing.
- **Traps:** with the Vitest runner `coverageAnalysis` is ignored and Browser Mode is not supported. Put generated folders in `ignorePatterns`. `--incremental` keeps results in `reports/stryker-incremental.json`; add `--force` to rerun the mutants in scope.

## Stryker.NET

Install as a local tool: `dotnet new tool-manifest` (skip it if the project has a manifest), then `dotnet tool install dotnet-stryker`. Version 5.2.0.

- **Run:** in the folder of the unit test project, `dotnet stryker --mutate "**/LinkPolicy.cs" --reporter cleartext`. Add `--project <Name.csproj>` when the test project references several projects. A line range is `{10..40}` after the path. `--since:<ref>` mutates only what changed since a branch or commit. `--concurrency 1` gives one worker.
- **Config:** optional, `stryker-config.json` in the same folder, with the settings inside a `stryker-config` object.
- **Output:** the default reporters are `html` and `progress`. Reports go to `StrykerOutput/<timestamp>/reports/`. Stryker writes a `.gitignore` there that hides everything, so git status shows nothing. Look at the folder.
- **Exclude:** `// Stryker disable once Equality: <reason>`. `Equality` is the operator name for comparisons.

## Pitest (Java, Kotlin)

Maven, inside `<plugins>`:

```xml
<plugin>
  <groupId>org.pitest</groupId>
  <artifactId>pitest-maven</artifactId>
  <version>1.31.1</version>
  <dependencies>
    <dependency>
      <groupId>org.pitest</groupId>
      <artifactId>pitest-junit5-plugin</artifactId>
      <version>1.2.3</version>
    </dependency>
  </dependencies>
</plugin>
```

The dependency is for JUnit 5. Leave it out for JUnit 4.

- **Run:** `mvn test-compile org.pitest:pitest-maven:mutationCoverage -DtargetClasses=com.example.links.LinkPolicy -DtargetTests=com.example.links.LinkPolicyTest`.
- **Gradle:** plugin `info.solidsoft.pitest` 1.19.0, task `gradle pitest`. Set `junit5PluginVersion` for JUnit 5 and `targetClasses` in the build file, because the plugin has no command line option for them. Reports go to `build/reports/pitest`.
- **Output:** always files, in `target/pit-reports/`, as HTML by default.
- **Score:** timeouts count as detected.
- **Faults:** the boundary operator, `<` to `<=`, is on by default.
- **Exclude:** an annotation named `DoNotMutate`, with class or runtime retention, on the method. It covers the whole method, or the whole class if you put it there. Say that in the approval question.
- **Tests that kill nothing:** `fullMutationMatrix` records every killing test, but only with XML output (`outputFormats`). It is slow because no mutant stops at the first failure.
- **Traps:** in Kotlin, a mutant that matches no source line may sit in code the compiler made. Check that before you write a claim. `withHistory` reuses results in later runs.

## mutmut (Python)

Install in the project's virtual environment. Version 3.10.0 needs Python 3.10 or newer. It runs on Windows too, more slowly, because every mutant starts a new Python process.

`pyproject.toml`:

```toml
[tool.mutmut]
source_paths = ["src/links"]
pytest_add_cli_args_test_selection = ["tests/links"]
```

- **Config trap:** `source_paths` must be an array. The loader reads a plain string letter by letter and so finds no source. Before 3.6.0 the key was `paths_to_mutate`.
- **Run:** `mutmut run`, or `mutmut run "links.policy.is_expired*"` for matching mutants, which needs no config change. `--max-children 1` gives one worker.
- **Read:** `mutmut results` lists the mutants that were not killed, and `mutmut show <name>` prints one change. `mutmut browse` is interactive, so do not use it.
- **Output:** always the folder `mutants/`. mutmut adds no `.gitignore` for it.
- **Faults:** `<` becomes `<=`. Text gets `XX` around it or changes case.
- **Exclude:** `# pragma: no mutate` on the line, with the reason in the comment above. It silences every mutant on the line. `# pragma: no mutate block` covers a whole block.
- **Old versions:** before 3.9.0 a new test did not change a survivor's stored result until `mutants/` was deleted (project history, 3.9.0). There, ask for a yes and delete the folder before the confirming run. From 3.9.0 on, survivors run again when you add or edit a test.

## cargo-mutants (Rust)

`cargo install --locked cargo-mutants` installs for the user, not the project, so say that when you ask. Version 27.1.0.

- **Run:** `cargo mutants -f src/links.rs`. First list the mutants with `cargo mutants --list -f src/links.rs`. `-j 1` gives one worker.
- **Changed lines only:** `--in-diff` takes a diff file, not a branch name. Write the file first with `git diff --output=<scratch>/change.diff <base>`, then run `cargo mutants --in-diff <scratch>/change.diff`.
- **Config:** optional, `.cargo/mutants.toml` with `examine_globs`, `exclude_globs` and `exclude_re`. Read it for old exclusions.
- **Output:** always `mutants.out/`. `missed.txt` holds the survivors, `caught.txt`, `timeout.txt` and `unviable.txt` the rest. A new run renames the old folder to `mutants.out.old` and deletes the one before. `--output <folder>` puts it elsewhere.
- **Exit code:** 0 for no gaps, 2 for missed mutants, 3 for timeouts, 4 when the unchanged code fails its tests.
- **Faults:** `<` becomes `==` or `>`, and `<=` becomes only `>`. Function results are replaced with simple values. It does not turn `<` into `<=`, so check every limit by hand.
- **Exclude:** `#[mutants::skip]` on the function, which needs the `mutants` crate as a normal dependency. It covers the whole function, or a whole `impl` or `mod`. Say that in the approval question, and that a production dependency is added.

## Infection (PHP)

`composer require --dev infection/infection`. Version 0.35.16 needs PHP 8.3 or newer and a coverage driver, such as PCOV or Xdebug.

`infection.json5`, written by hand:

```json5
{
  "source": { "directories": ["src"] }
}
```

- **Run:** `vendor/bin/infection src/LinkPolicy.php --show-mutations --threads=1`. The path argument exists since 0.34.0 and replaces `--filter`. `--git-diff-lines` mutates changed lines only, and `--git-diff-base=<ref>` sets the base.
- **Output:** the console, with 20 changes by default. It writes a log only if `logs` is configured.
- **Score:** MSI counts timeouts as detected, unless `--with-timeouts` is given. The covered score leaves out mutants that no test runs. Report MSI.
- **Faults:** `<` becomes `<=`.
- **Exclude:** `/** @infection-ignore-all */`. It covers the class, method or statement below it and everything inside. Put it on the smallest statement and say what it covers.

## gremlins (Go)

`go install github.com/go-gremlins/gremlins/cmd/gremlins@v0.10.2` installs for the user. The build needs Go 1.27 or newer.

- **Run:** from the root of the module, `gremlins unleash ./internal/links`. Pass the build tags the tests need with `--tags`. `--diff <ref>` mutates changed code only, and `--workers 1` gives one worker.
- **Output:** the console. `--output <file>` writes JSON.
- **Score:** efficacy is killed divided by killed plus lived. Mutants that no test covers are not in it, so report them beside it. Neither are timeouts.
- **Timeouts:** `--timeout-coefficient` is 5 by default. Read `gotchas.md` before you raise it.
- **Faults:** nine of the eleven operators are on, and `<` becomes `<=`. Off by default are `invert-bitwise` and `invert-loopctrl`.
- **Exclude:** `//nomutant:<type> <reason>`, with no space after the slashes, or `//nomutant:all`. At the end of a code line it covers that statement. On its own line it covers whatever starts on the next line, which can be a whole function. Before the package clause it covers the file. A bare `//nomutant` does nothing. An excluded mutant shows as `SKIPPED`.

## mutant (Ruby)

Free for open source with `--usage opensource`, and paid for commercial work. Say that before you ask to install the gems `mutant` and `mutant-rspec`. Version 0.17.1.

- **Run:** `mutant run --use rspec --usage opensource --require ./lib/links 'LinkPolicy#expired?'`. The last argument names what to mutate.
- **Config:** optional, `.mutant.yml`.
- **Output:** results go to `.mutant/results/`.
- **Exclude:** the comment `# mutant:disable` above a method. It covers the whole method.

## Other stacks

- Scala: stryker4s 1.1.2, an sbt plugin, `sbt stryker`.
- Swift: Muter 17. Its docs install it through Homebrew, which this skill does not do, so ask the user how to install it.
- C and C++: Mull 0.40.0. It needs a matching Clang version and a special build, so expect setup work.

For another stack, look for a tool with a release in the last year and working docs.
