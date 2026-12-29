---
name: tdd
description: "Build features and fix bugs with the failing test written first. Use when the user names TDD, red-green-refactor or test-first, asks to start from a failing test, or wants integration tests written. Not for only running a suite, or for judging existing tests (mutation-testing)."
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Test-driven development

Watching a test fail proves that it can detect the missing behaviour. Work through one behaviour at a time: a failing test (red), the least code that passes it (green), then a tidy-up while everything still passes (refactor).

## 1. Learn the project

- Find the test command in `AGENTS.md`, then in build files, repo scripts and the CI setup. Never guess it from the language. While you work, run only the test in hand.
- Take the words for test names and interfaces from the glossary: `GLOSSARY.md`, or the file `AGENTS.md` names. Follow the architecture decision records for the code you change.
- Restore a runner or package that the project already pins without asking. If there is no runner, or a test needs an unpinned package, name it, give the reason and wait for the owner's yes.

Done when you can run one test by itself.

## 2. Choose and agree the seams

A seam is a place where a module meets its callers, so behaviour can be used, observed or swapped there without editing the module. A test calls the code at a seam, as a real caller would, and checks only what that caller can see.

Prefer the seam closest to the user that still runs fast and points to the cause when it fails. Go lower for logic with many cases. Skip code that only passes values along.

**Agree the seams.** Before the first test, write one line per seam: what a test there would catch and what it would miss. For example: "`sendTime()`: catches wrong quiet-hours rules, misses a scheduler that never calls it."

- Attended session: show the list and wait for the person's agreement.
- Unattended session: state the list and your choice, then go on.

If the interface is unclear, or you cannot tell what it should hide, read `kit-docs/codebase-design/README.md` in the agent config folder. Use it for vocabulary, not as a procedure.

Done when every behaviour you will build has a seam that is agreed or stated.

## 3. Run one cycle per behaviour

1. **Write one test.** Start with the simplest case that forces real code, then edges, then errors. Name what the system does for its caller, so that the test names alone tell a newcomer what it can do. Read [tests.md](tests.md) before you write or judge a test, and [mocking.md](mocking.md) before you replace anything with a stand-in.
2. **Run it and read the message.** Predict the message first, then compare. Only the first result permits code:

   | First run | Meaning | Do |
   |---|---|---|
   | GOOD red | Fails because the behaviour is missing | Write the code |
   | BAD red | Fails for another cause: a typo, a wrong import, broken setup | Repair the test |
   | false pass | Passes without the behaviour | Rewrite the test |
   | NON-red | Never reaches a check, so it cannot fail | Rewrite the test |

   A missing function gives an import or type error first. Add a stub that returns a wrong value, so that the test reaches its check.
3. **Write the least code that passes.** Add nothing for a test you have not written. Do not touch the test in this step.
4. **Refactor on green.** This is the third step of red-green-refactor. Improve names and structure only while the tests pass, add no behaviour, leave the tests alone and rerun them after each change. If one fails, undo that change.
5. **Choose the next test from what you learned.** Put cases that differ only in data in one table.

### A worked cycle

A reminder that falls in quiet hours must wait until they end.

```ts
const QUIET = { start: "12:00", end: "14:00" };
const DURING = "13:00";

test("holds a reminder until quiet hours end", () => {
  expect(sendTime(DURING, QUIET)).toBe(QUIET.end);
});
```

- The first run cannot find `sendTime`. Add a stub that returns the time it was given.
- The second run expects `14:00` and receives `13:00`. This is GOOD red: the code ran and the reminder was not held.
- The least code is `return quiet.end;`. It passes, and it is clearly wrong at 09:00.
- That fault is the next test: "sends at once outside quiet hours". It expects `09:00`, receives `14:00` and forces the condition `now >= quiet.start && now < quiet.end`.
- The condition fails for quiet hours from 22:00 to 07:00, so the overnight case comes after that.

## 4. Reject bad tests

A good test stays valid when the code is reorganised and the behaviour is unchanged. Look for four faults:

- **Tied to the inside.** It replaces the code's own helpers, calls private functions or checks the result by a back route. Move it to the seam.
- **Cannot disagree with the code.** Its expected value repeats the code's calculation, was copied from its output or is compared with itself. Take the value from the specification, a case worked by hand or a known correct result.
- **Written in bulk.** Tests for many behaviours, written before any code, describe a guessed design. Finish one behaviour first.
- **Dependent on other tests.** It changes with run order because of shared state, the clock or random values. Give each test its own data, remove that data afterwards, and fix the time and the seed.

If a test is unstable, wait for the condition it needs, not for a fixed time. Do not add automatic retries: they hide the fault.

## Special cases

- **A bug.** Write the test that shows the bug before the repair, following "Regression test" in the `diagnosing-bugs` skill. Recreate how the bug really happens. If no seam allows that, report it instead of adding a token test.
- **Code without tests.** Before you change it, record its present behaviour in a test. That test passes at once, on purpose. Label it as existing behaviour, then start a cycle for the change.
- **A poor fit.** Do not force a test first on a throwaway trial, a pure layout change or generated code. Discard the trial and build the real version test-first, look at the layout in the running app, or test the generator. Say which you did.

## In the delivery flow

Two agents share the cycle here (`kit-docs/stages.md` in the agent config folder). With no such flow, one session does all of it.

- The planned brief already settles every seam. The test author skips "Agree the seams" and asks nobody.
- The test author writes the red tests for one slice, sorts each first run into the four results, and commits them with the trailer `Stage: test`. It adds no stub to production code, so failing on the missing function is GOOD red here.
- The orchestrating session runs `kit-bin/gates/test-first --red --base REF`. This proves only that the project's check failed. One failing test can hide a false pass beside it, so the test author reads every result.
- The builder makes the slice green, may refactor while it is green, and leaves every test as it is.
- One slice goes from red to green before the next begins. Several tests for one slice are normal; tests for several slices at once are the bulk fault. Only the brief can say that a slice has no tests.
- The test author is finished when all its tests are GOOD red. "Finish" is for the builder and the lone session.
- The test author's notes in the slice folder are also called `tests.md`. This skill's `tests.md` is a different file.

## Finish

Done when:

- Every test passes with the project's command, and the number that ran is what you expect. An empty run is a failure, whatever it reports.
- No test was removed, skipped or weakened to get there.
- Your report names each behaviour covered and anything you could not test.

## Gotchas

- An assertion fails, so you loosen it. Return to the source of the expected value. Change the test only if that source proves it wrong.
- You edit the test and the code in one step, so a pass no longer shows which edit caused it. Change one, run, then change the other.
- You mock the module under test, so the test checks the mock.
- You accept a snapshot unread. Read every line, or assert the few values that matter.
- A name filter matches no test and the run looks clean. Check the count.
- A new test passes at once because earlier code already covers it. Break that code briefly to see the test fail, restore it, and drop the test if it catches nothing new.
