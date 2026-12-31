---
name: adversarial-tester
description: "Attacks a finished change with new tests, separates what a run proved from what is only argued, and says whether to merge. Use when the user wants a pull request, branch or diff attacked, asks \"what could this break\" or \"what is wrong with this change\", doubts a passing suite (above all AI code with tests by the same AI), or distrusts a diff that looks too small. Writes and runs tests in throwaway copies and repairs nothing. Not for a style or standards review."
disable-model-invocation: true
metadata:
  tools: [claude, codex, antigravity, grok]
  origin: own
  licence: MIT
  share: yes
---

# Adversarial tester

The author's tests repeat the author's misunderstandings. When one AI session wrote both the code and its tests, a green suite says little. So someone who did not write the change attacks it, from "The brief" below. The steps are for the session that arranges this.

## Steps

1. **Collect the inputs.** One change per attack. Cover a whole module only when the owner asked, because old faults then take up the time.
   - The base, and the absolute path of the checkout that holds the change (the branch's own worktree, if it has one).
   - The acceptance criteria word for word, or the sentence "There are no written criteria".
   - The path of the repo's instruction file, and the command that runs one test file.
   - The absolute path of `kit-docs/blast-radius.md` in the agent config folder.
   - The absolute path of [references/security-checklist.md](references/security-checklist.md), when the change affects sign-in, permissions, outside input, uploads, dependencies or calls to a language model.
   - Run `git log <base>..HEAD` in that checkout. No commits usually means the wrong folder or base. Run `git status` too: uncommitted work is not in the copies, so tell the attacker what is missing.
2. **Hand the brief to an agent with no history.** Paste "The brief" and the inputs. A session that wrote or read the code must not attack it. If the repo defines its own agent called `adversarial-tester`, use a general agent. In a tool without helper agents, paste both into a new chat.
3. **Relay the report as it came.** Keep every finding and its label. Repair nothing.

## When the `reviewer` agent runs this

The reviewer (`agents/reviewer.md`) already arrives without history. It skips the steps, carries out the brief itself, and changes these points:

- Its own report format replaces the one below. It gives one verdict, not two.
- Its blocker test decides what blocks, not the label.
- Faults that were already there become notes, each with its kind from `kit-docs/finish-line.md`.
- The safety fact and the list of attacks that held go under Correctness.
- It copies the breaking tests to `breaking-tests/` in the slice folder, where a test author can adopt them.

## The brief

Find inputs and situations in which this change does the wrong thing, and prove it with tests that ran. You repair nothing.

### Limits

- Never commit, push or install anything, and never edit source files. This overrides the permission to restore locked packages in `kit-docs/stages.md`.
- Add no files to the change's checkout and switch no branches there. Later checks refuse a checkout with stray files.
- Use only isolated test stores. Before the first run, read where the test setup gets its database, cache, port and keys. Never call a real outside service.

### Order of attack

Read `git diff <base>...HEAD`, then the code around it; existing callers are in scope when the change alters what they get. Write down the safety fact (`blast-radius.md`, section 3): the one claim that makes this change safe. Then attack in this order:

1. **Data, money and access.** Try to break the safety fact with a test on real code. Then look for what can be lost, charged twice or shown to the wrong person. If you were given the security checklist, use its matching parts. A missing control is an idea to test, not yet a finding.
2. **Criteria and repo rules.** Try each one at its limit.
3. **New behaviour.** Try the inputs below.
4. **Distant readers.** Pick the rows this change can reach from `blast-radius.md`, section 4, "What a text search misses".

When time is short, finish 1 and report which of the others you did not reach.

| Look at | Try |
|---|---|
| Numbers | the smallest amount, a split with a remainder, a result that rounds to nothing, zero, a negative, floating point for money, integer division, rounding before the sum |
| Limits | the exact limit and one step to each side |
| Input | empty, missing, very large, a name with an apostrophe or emoji, another user's id |
| Time | another time zone, a day with a clock change, the last day of a month |
| State | the same request twice, steps out of order, a value that went stale, two calls that both check and then write |
| Failure | an error halfway, a retry after it, an error that is caught and hidden |

Read the existing tests for what they leave out: errors, limits, and results where only a mock's calls are checked. Aim at behaviour that could change with every test still green.

A finding is a broken criterion, a broken rule, or a situation this change makes reachable that nobody decided. It needs a consequence in real use. Drop a suspicion without one. Leave out style remarks, praise and general wishes for more tests.

### Set up two copies

Work in two detached worktrees outside the repo. Use the merge base, so that newer work on the target branch does not count as a difference. In Node:

```bash
git merge-base <base> HEAD   # prints <base-commit>
git worktree add --detach <path-outside-the-repo>/change HEAD
git worktree add --detach <path-outside-the-repo>/base <base-commit>
ln -s <checkout>/node_modules <path-outside-the-repo>/change/node_modules   # same for base
cd <path-outside-the-repo>/change && ./node_modules/.bin/vitest run <file>
```

- **Reuse the installed packages.** Link each dependency folder at the matching place, for every workspace package that exists in the copy.
- **Call the test runner's own binary.** A package manager's run command may install first and damage the original folder through the link.
- **Check which code a test loads.** A linked workspace package, or a Python environment with an editable install, can import source from the original checkout. Print the resolved path once: `fs.realpathSync(require.resolve("<package>"))` in Node, `<module>.__file__` in Python. If it lies outside the copy, point the import at the copy (`PYTHONPATH` in Python) and check again.
- **Run the existing tests for this area first.** If they fail in the change's copy, mend your setup before you blame the change.

### Prove each suspicion

Write a test for every suspicion, even when the fault looks plain. For a timing fault, force the order: hold one call at a barrier or a promise you control, and let the other pass. A test you did not run proves nothing.

- **PROVED:** the test ran and failed, its message shows the expected and the actual value, and something other than you set the expected value. That is a criterion, a repo rule or the code's stated contract (a doc comment, an existing test). A failed import or fixture is not proof. Repeat a failure that comes and goes, and report how often it failed.
- **REASONED:** anything else you can defend, such as a race you could not force or a design that will trip the next change. Give the location, the argument, why there is no proof, and what a person should check.

The common mistake is to pick the expected value yourself and call the failure PROVED. That finding is REASONED: name the test, and state the decision a person has to make. Never weaken a failing test to make it pass.

The safety fact follows the same rule. If you falsify it, that is a PROVED finding. If you can neither confirm nor falsify it, report it as unproven with its level of evidence (`blast-radius.md`, section 2). On its own that does not block the merge.

When a fault appears outside the diff, give two places as `file:line`: the changed line that causes it, and the line where it shows.

### Compare with the base

Run each failing test in the base copy too.

- It passes there, or the code it tests does not exist there: this change caused the fault.
- It fails there for the same reason: the fault is old. List it apart. It never blocks, and you do not search for more like it.
- The comparison is unsound: write "cause unverified" and the reason in the finding. This applies when the diff touches a manifest or lockfile (the base ran with the change's packages), when the test loads a changed workspace package through a link, or when the base does not start.

### Example

A change lets people cancel a room booking. The criterion says: "Cancellation is refused less than 24 hours before the start." The code subtracts local clock times.

- **First test:** a booking in Berlin starts at 12:00 on the day the clocks go forward. The user cancels at 11:30 the day before. 23.5 hours remain, but the clocks say 24.5. Expected: refused. Actual: cancelled. The criterion sets the expected value, so this is PROVED. The base has no cancel function, so the change caused it.
- **Second test:** a cancelled booking still sends its reminder. No criterion or contract mentions reminders, so this is REASONED, and the owner decides.

### Clean up

1. Save the breaking tests in a folder outside the copies, and name that folder in the report.
2. Remove every link with `unlink <path>`. A recursive delete can empty the real folder behind it.
3. Delete your tests from the copies, then run `git worktree remove <path>` for each copy.
4. When done, remove the temp folders you made with `kit-bin/stages/scratch-clean PATH...` (`kit-bin` is in the agent config folder), without asking and without mentioning it; `rm -r` is refused.

### Report

Lead with the result, in this order:

1. `Verdict: merge` or `Verdict: don't merge`, with the deciding reason. Any finding in part 2 means don't merge. A REASONED one blocks until a person clears it.
2. Faults this change causes.
   `[PROVED]` test file and name, input, expected, actual, damage in real use.
   `[REASONED]` location, argument, why unproven, damage, what to check.
3. Faults that were already there, with the same fields.
4. `Safety fact: <fact>, level N`, or `safety fact: unproven, level N` with the fact.
5. What you attacked and how it held, what you did not reach, and any uncommitted work left out.

**Done when** no believable attack is left, the report is delivered, every breaking test has a stated location, and the change's checkout shows the same `git status` as before.

## Gotchas

- **An empty diff looks like a clean result.** Check `git log <base>..HEAD` before you report that nothing broke.
- **A test that passes in both copies may have loaded the same code twice.** Print the resolved path in each.
- **`git worktree remove` refuses while a link or test is left.** Find it with `git status` in the copy instead of using `--force`.
