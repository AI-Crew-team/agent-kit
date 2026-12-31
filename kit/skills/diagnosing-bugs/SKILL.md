---
name: diagnosing-bugs
description: "Finds the proven cause of a bug or slowdown, then fixes it where that is the job. Use when the user asks to debug or diagnose something, or reports that it is broken, throws, fails, gives wrong results or became slow. Not for explaining a concept or building a feature test-first."
metadata:
  tools: [claude, codex, antigravity, grok]
  origin: own
  licence: MIT
  share: yes
---

# Diagnosing bugs

Follow the steps in order. If you leave one out, say which and why. In a project that works in stages, or as a subagent, read "Where your job ends" first.

**Short path.** When a test already fails for the reported reason and the error points at one evident slip, skip the reducing. Still name two rival causes and what rules them out, turn the fault on and off, and do "Regression test" and "Finish".

## Read the evidence

- Read the project's instructions, its glossary (`GLOSSARY.md`, or where `AGENTS.md` says) and recorded design decisions about the affected code. Use the glossary's names.
- Read the full error and stack trace. Find out when it began and what changed then in code, configuration, dependencies and data. This tells you where to build the command. It is not yet a cause.
- Write `[REDACTED]` for secrets in every command, output, saved request and log you show. Quote only the relevant lines, because headers often hold tokens. Scripts read credentials from environment variables. If hiding a value removes what the diagnosis needs, tell the user and ask.

## Get a command that fails

Spend the most effort here. Name no cause until this command exists and has failed. If you notice that you are reading code to explain the fault, come back to this step.

Look first at what the project has. A `.claude/skills/verify-*/` skill may have a driver: `launch` starts the app, `cli` or `http` drives it, `cleanup` stops it. It starts with no data, so it does not suit a fault that needs real data. In a formal model check, a violated property can be your failing command.

| The fault | Try first | Then |
| --- | --- | --- |
| Always happens | A test at the lowest level that reaches it | A scripted request to a local server, a command-line run on a saved input compared with known correct output, or a scripted browser that checks page content, console or network |
| Happens sometimes | The same action in a loop, counting failures | Parallel runs, load, a delay inside the suspected race, or many generated inputs with the seed printed |
| Only in one environment | Compare versions, settings, data, time zone, locale, permissions and load. Copy differences over one at a time | A recorded request, message or log fed back into the code |
| Worked before | Bisection between a known good and a known bad commit, data set or version | One input through both versions, outputs compared |
| Is slow | A timed run on data of the reported size | A small program that starts only the slow part, with stand-ins for the rest |

Run `git bisect run <check>` in a separate worktree, away from uncommitted work. The check exits 125 for a commit it cannot build.

If only a person can trigger the fault, copy `scripts/hitl-loop.template.sh` to the scratch folder, edit the marked part, and ask the user to run the copy in their own terminal and paste back the block it prints. That text is the command's output.

Restore tools the project pins without asking. For any other tool, give its name and the reason, then wait for the owner's yes. Write down the process ID of each server or browser when you start it.

Improve the command until all of these hold:

- It checks the reported symptom on the code path that produces it. "It did not crash" is not a check.
- It gives the same answer each time. Fix the clock, random seed, files and network.
- It takes seconds. Reuse setup and drop unrelated start-up.
- You can run it alone, unless it is the script above.

For an intermittent fault, raise the failure rate. One failure in two runs is workable. One in a hundred is not.

If several ways fail, stop. Report what you tried and make no claim about the cause. Ask for access to an environment where it happens, a recording or dump with secrets removed, or permission for temporary instrumentation in production.

Done when you have run the command, seen it fail for the reported reason, and shown the command and its output.

## Reduce the case

1. Compare the failure with the report. A neighbouring error leads to the wrong fix.
2. Write down the exact symptom, such as the message, wrong value or time, to compare after the fix.
3. Remove one input, setting, step or caller, and run again. Put it back if the fault disappears. Fewer parts mean fewer suspects, and the rest becomes the regression test.

Done when every part left is needed for the failure.

## Prove the cause

1. List three to five possible causes, most likely first, before you test one. A single idea gets believed too early. For each, write what you should observe if it is right and which change would remove or worsen the fault. Sharpen or drop an idea that predicts nothing.
2. Show the user the list. They may reorder it or rule something out. Go on without waiting.
3. Test one prediction per experiment and change one thing. Start with the experiment that separates the most candidates.
4. Look at the real state with a debugger or an interactive session. If you cannot, log a few values where the candidates would differ. Give every temporary log line one unique marker, such as `[dbg-7f3a]`.

**Slow code.** Logging seldom helps. Measure a baseline with a timer, profiler or query plan, then narrow down. Agree on a target with the user, or state the one you use. Repeat the runs, report the spread, and keep the machine and data the same before and after. Read `kit-docs/principles/explain-the-number.md` in the agent config folder before you trust or report a number.

**Every candidate failed.** Return to the reduced case. Print a marker from the code you edit to prove it is the code that runs, not a stale build, a cache or a second copy. List what you took as given, such as "this is called once", and check each item. Then write a new list. After three failed fixes, undo them, stop and report what each one ruled out.

Done when changing one thing turns the fault off, changing it back turns it on, and the cause explains every symptom you recorded.

## Regression test

Where the repo works with worktrees, change tests and code there.

1. Turn the reduced case into a test at a seam, the public boundary a test works through. Repeat the situation that caused the fault, with the same callers in the same order. If two calls in a row cause it, a test of one call proves nothing.
2. See the test fail with the recorded symptom.
3. Repair the place where the wrong state begins, and look for the same fault elsewhere, as `kit-docs/principles/fix-root-causes.md` in the agent config folder says.
4. See the test pass. Then run the first, unreduced reproduction.

If no seam can hold such a test, do not write a weaker one. Report the gap as an `Improvement` in the project's list of noticed findings, or in your final report if there is no list.

If you break code or data on purpose to see a test fail, first save an untouched copy in the scratch folder. Compare with it to confirm the edit took effect. Undo the edit by hand, and compare again.

After fixing an intermittent fault, run enough times that luck is unlikely. With failure rate p, n clean runs happen by chance with probability (1 - p)^n. For under 1%, p = 0.5 needs 7 runs and p = 0.1 needs 44.

Leave other defects out of this change. Classify each as `Critical`, `Bug`, `Workaround`, `Edge case` or `Improvement` by `kit-docs/finish-line.md` in the agent config folder, and route it as the project says. A check that already fails on the main branch is a `Bug`.

## Finish

- The full reproduction passes, and slow code meets its target. The regression test passes, or you explained why there is none.
- Delete your marked log lines one by one, search until the marker is gone, then read the diff. Do not restore the whole file from version control, because that also discards uncommitted work.
- Stop the processes you started by recorded process ID, and delete your own temporary files by exact path, temp folders with `kit-bin/stages/scratch-clean PATH...` (`kit-bin` is in the agent config folder), since `rm -r` is refused. This needs no permission and no mention. A verification driver's `cleanup` does it for its own processes. For anything you did not create, list it and wait for a yes.
- State the proven cause in your last message and in the commit or change request text. You may commit to a short-lived branch unasked. A long-lived branch needs a request.

## Where your job ends

Keep temporary reproductions in the scratch folder, where the project's test run does not collect them. `kit-docs/stages.md` in the agent config folder describes the stages.

- **Diagnosing session in a staged project.** Stop once the cause is proven. Write no test and no fix. Clean up as in "Finish". Hand over the failing command, the reduced case, the proven cause and the seam where a test can catch it.
- **Builder.** The failing test you were given is your reproduction. Change product code only. Never touch a test or feature file, even for temporary logging. If the diagnosis shows the test is wrong, report why and end with `RESULT: disputed` alone on the last line. Report any extra test the fix needs.
- **Subagent.** Put a question to the session that started you, and end with `RESULT: needs-input` alone on the last line. Where a yes is required to remove or stop something, report the list and do not wait.
- **No stages.** You diagnose and fix.

## Example

Report: "The order import loses an order for some shops."

- Command: import one shop's saved file and compare the count. It prints `expected 41, got 40` every time.
- Reduced: a file with one order and no final line break imports 0 orders.
- Candidates: the reader drops an unfinished last line (a line break fixes it), a filter rejects that order (it stays lost when it is not last), or the last batch is never saved (it stays lost with a line break).
- Proof: adding the line break brings the order back, and removing it loses the order again.
- Fix: the reader emits what is left at the end of the file. The test imports such a file through the public import function. The refund import uses the same reader, so check it too.

## Gotchas

- In plan mode or a read-only task you cannot build the command. Call the cause unproven, and make the failing command the first step of the plan.
- If you never saw the fault, say so before you name any suspect. An old log or one slow timing does not replace a failed run.
- An obvious cause still needs at least two rivals.
- A fault that disappears when you add logging or a debugger often depends on timing. Record values in memory and print them at the end.
