---
name: mutation-testing
description: "Measure whether a test suite notices wrong code, with a real mutation tool, and close the gaps it finds. Use when someone doubts that tests are any good, coverage is high but trust is low, an AI wrote or changed the tests, or the user names mutation testing, a mutation score, surviving mutants or a tool such as Stryker, Pitest, mutmut, Infection, gremlins or cargo-mutants. Not for writing one ordinary test or for finding out why tests are flaky."
metadata:
  tools: [claude, codex, antigravity, grok]
  origin: own
  licence: MIT
  share: yes
---

# Mutation testing

Coverage tells you which lines ran. It does not tell you whether a wrong result would be noticed. A mutation tool makes one small fault in the code (a mutant), runs the tests, and records whether any test failed. A failure means the mutant was killed. No failure means it survived, and the tests have a gap or the change makes no difference. The outcome is a set of explained survivors and better tests. The score is a by-product. It measures the present tests against the present code, so a requirement nobody coded never lowers it.

`kit-docs/` and `kit-bin/` below are in the agent config folder.

## Rules for the whole run

- Only a run of the tool gives a score or a kill. Changing the code by hand may help you design a test, but the tool's rerun decides.
- Never change a setting to raise the score: no excluded files, disabled operators, skipped tests or longer timeouts. `references/gotchas.md` has one exception, for gremlins.
- Leave production code alone. You may change tests, build files and tool settings. Where the language keeps tests in the source file (Rust test modules, Python doctests), change only the test part and say so in the report. The only other exception is an approved exclusion comment (step 7).
- Ask before you install a tool that the project does not have, and name the exact command. A package the project's lockfile or manifest already names is not new: install it and go on. Never install through Homebrew.
- Send one plain command per shell call, without loops, chains or pipes. Permission lists match simple commands, and an unattended run is refused otherwise.
- Keep temporary files in the project's ignored scratch space or your own workspace, and delete tool output only after a yes. A test that depends on the state of the machine is a finding. Do not alter the machine to steady it.

## 1. Check that a run can mean something

Run the whole suite twice, from the package that holds the target.

| What you see | What you do |
|---|---|
| Both runs pass | Note how long one run takes and go on |
| A test fails both times | Stop. Do not leave the test out to get past this |
| The two runs differ | Repair the flaky test if the fault is visible and lies in the test, without inventing a requirement. Otherwise stop and name it |
| Only end-to-end or CI-only tests exist, or a run takes more than a few minutes | Stop. The missing fast suite is the result to report |

Report a stopped run as `BLOCKED`, with the reason and the next step.

## 2. Choose the scope

Take the file the user named. Otherwise take the module whose unnoticed fault would cost most: money, permissions, stored data. The README and the folder layout show where that is. Say which module you chose and why. Leave the whole repository for later, unless it is tiny. Then read the module's tests. Where one test checks several behaviours, split it and keep every assertion, so that a result points to one rule. Repeat step 1 after a split. The scope may grow between runs. It never shrinks to avoid survivors. If you had to save a scope in a config file, undo that at the end.

## 3. Choose the tool

A project whose `agent-kit.json` has a `mutation` object has decided. Use its tool and configuration and add no second one. To check only the lines a change touched, commit and run `kit-bin/gates/mutation-gate --base <ref>`: exit 0 means no survivor, 1 means survivors, 2 means the run is not valid. An exit 0 that prints no summary line measured nothing. The keys are in `kit-docs/project-adapter.md`.

Otherwise use what is installed, or choose by stack: StrykerJS for JavaScript and TypeScript, Stryker.NET for .NET, Pitest for Java and Kotlin, mutmut for Python, cargo-mutants for Rust, Infection for PHP. `references/tools.md` also covers Go, Ruby and others.

Read that tool's section in `references/tools.md` for the install command, a small configuration, a narrow run and its traps. Write the configuration by hand: an interactive setup hangs a session without a terminal. If the user refuses the install, or nobody can answer, end as `BLOCKED` and give the command.

## 4. Run it and read the result

Estimate the time first: mutants times the time of the tests each one runs, divided by workers. If that is long, tell the user and agree a limit in time or in survivors before you start. Prefer console output, so that nothing is left on disk.

Read `references/gotchas.md` before you trust the number. Then sort what was not killed:
- **No test runs the line.** Write the missing test first. This needs no claim and no judge.
- **Timed out.** Repeat with one worker before you believe it.
- **Survived.** Describe it in one sentence for a person who does not test: the change, one concrete input, and the wrong result that would get through. "If `>=` became `>`, a link that expires at 12:00:00 would still open at 12:00:00."

The type of change points to the gap. A changed comparison means no input sits exactly on the limit. A removed call means nobody checks a side effect. A replaced return value means the result is never asserted. A condition fixed to true or false means one branch is untested.

Order survivors by harm: money, permissions and lost data first, then limits, then logs and formatting. With more than about fifteen, group them by function and cause, fix the worst group, and report the other groups with counts. If only deleting code would kill a mutant, the code may be dead or redundant. Report that and write no test for it. In the delivery flow it goes to a builder.

## 5. Write tests that kill

Find an input for which the original and the mutant give different results. Assert the exact result through the public entry point. Use one test per rule, and test a limit below it, on it and above it. For `return now >= expiresAt` and the mutant `now > expiresAt`:

```ts
// Weak: the original and the mutant both return true here.
test("expired link", () => expect(isExpired(LONG_AFTER, EXPIRES_AT)).toBe(true));
// Kills it: only the original returns true at the exact moment.
test("a link is expired from its expiry moment on", () => expect(isExpired(EXPIRES_AT, EXPIRES_AT)).toBe(true));
```

Read each new test as if you had never seen the mutant. If it states no behaviour that a user or caller cares about, drop that new test and write a claim instead. Tests that existed before you started stay, even when they killed nothing.

Rerun the tool to see each kill. If killing a mutant needs a change to production code, report that as a finding.

## 6. Have claims judged

If you think no input can expose a mutant, write a claim: the reason, and whether it holds for every input or only for today's callers. You want a green result, so you do not decide.

1. Give each claim to its own new agent. Attach five things: the path, the original line inside its whole function, the mutant with its operator, the claim, and the command that runs the tests. Add nothing else.
2. Use the `mutation-judge` agent (in Codex or Grok, a new agent that gets `kit-agents/mutation-judge.md`). Where neither exists, pass the prompt in `references/judge.md` unchanged.
3. Start all judges together. Do not test the claims yourself while they run.

| Judge's result | What you do |
|---|---|
| `Verdict: killed` | The difference counts, however odd the input. Add the test if the judge only returned its text, run it, and rerun the tool. It must pass on the present code. If it fails, correct its expectation to what that code returns for the input, and report a suspected bug if that result looks wrong. Do not skip it or mark it as pending |
| `Verdict: equivalent` | The claim stands. Note `judged: no distinguishing input found` beside it and go to step 7 |
| No verdict | Start a new judge once. If that fails too, report that no judge was available and leave the claim open |

## 7. Settle the claims that stand

Outside the autoloop the owner decides about every exclusion. A judge's verdict supports the request and does not replace the answer. Put all standing claims in one question.

| Setting | What settles a claim | Where it goes |
|---|---|---|
| Delivery flow | the owner, asked once by `/playtest` | You only record the claim in `mutation-claims.md` of the slice |
| Autoloop | the judge's `equivalent` verdict | `/playtest` writes it to `mutation-exclusions.md` and lists it, so the owner can still reject it |
| Other work in a project with `agent-kit.json` | the owner | `mutation-exclusions.md` in the item's handoff folder, one line per mutant: `- path:line mutator: reason`. With no handoff folder, the report |
| Project without `agent-kit.json` | the user | the tool's own exclusion comment on the approved line, with the reason in it |
| Nobody can answer, outside the autoloop | nobody | Exclude nothing. List each claim as an open decision and leave the result red |

In a project with `agent-kit.json`, never add an exclusion comment to the source: the reviewer blocks it. `kit-docs/stages.md` has the details under "Mutation gate" and "Ask or decide". Some comments cover more than one mutant. `references/tools.md` says which, and the question must say so too.

## 8. Report

Put the result first, and use at most 200 words outside the table:

```markdown
<Tool>, `<scope>`: <score before> to <score after> (<killed> killed, <survived> survived, <not covered> not covered).

| Survivor in the first run | What would get through | Now |
|---|---|---|
| `src/links.ts:12`, `>=` to `>` | a link opens at its expiry moment | Killed by "a link is expired from its expiry moment on" |
| `src/links.ts:30`, `>` to `>=` | nothing found, judged: no distinguishing input found | needs approval |

Not measured: <the risks this score leaves out>
Files: <tests and settings changed; output left on disk, with its path>
Open decision: exclusion of `src/links.ts:30`, because <the claim in one sentence>.
```

Give every first-run survivor its own row. With grouped survivors, give the group and its count. Leave out setup history, how the judges reasoned and the inputs tried. If someone can answer, end on the approval question. With nobody to answer, end on the open decisions as statements.

Look at the file system for tool output, because a tool may add its own `.gitignore` and hide it from git. Delete it after a yes or add it to the project's `.gitignore`. Without an answer, leave it and name the path. A list of tests that killed nothing takes an extra run in some tools, so make it only on request. The user decides about those tests.

## Gotchas

- A percentage means nothing without the tool's name, since each tool makes different faults.
- No percentage is good everywhere, and 100% is not the aim. One survivor in payment code matters more than a high total, and a high score with unexplained survivors is not finished.
- Limits the tests never reach, text and SQL, timeouts, and signs of a dressed-up score are in `references/gotchas.md`.

## Done when

- No open survivor in scope can alter an amount, a permission or a stored record.
- Every other survivor has an explanation, or a judged claim with its approval or an open decision.
- A rerun of the tool showed each new test killing its mutant.
- The report is sent and names every file left behind.
