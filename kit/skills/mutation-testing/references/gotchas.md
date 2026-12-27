# Before you trust a score

Read this before you report a number, and before you write that a mutant is equivalent.

## What the number leaves out

**Tools make different faults.** Some turn a comparison into its neighbour, `<` into `<=`, which finds off-by-one faults. cargo-mutants does not: it turns `<=` only into `>`, and it often replaces the whole result of a function. A full score there can sit above a limit that nobody tested. List the generated mutants before you believe a high score.

**A limit no test reaches.** Suppose uploads are capped at 20 MB and the largest test file is 1 MB. If the tool makes no mutant of the number, the cap could be 2 MB or 200 MB and no result would show it. For each limit in scope, find by hand the test that reaches it. If there is none, write it.

**Text and SQL.** Tools mostly replace a string with an empty one, or an empty one with filler. They do not write a query that lacks `AND tenant_id = ?`. When the module builds queries, say in the report that the score covers none of their conditions, and check those with tests against a real database.

**Missing requirements.** Code that was never written has no mutants. Compare the module with its specification for that.

## Is it really equivalent?

A mutant is equivalent when no input gives a different result. This one is:

```js
if (names.length > 1) names.sort();
if (names.length >= 1) names.sort(); // mutant
```

The two differ only for a list of one name, and sorting one name changes nothing.

This one looks the same and is not:

```js
return a > b ? a : b;
return a >= b ? a : b; // mutant
```

For equal numbers both seem to return the same value. With `a = 0` and `b = -0` the original returns `-0` and the mutant returns `0`. `Object.is` sees the difference and `===` does not.

- Compare results with the strictest equality the language has. Signed zero, NaN and integer overflow deceive loose checks.
- "No caller sends that" is no reason for an exported function. A test can call it directly.
- A change in speed, memory or log text can be a real difference. Say what a user would notice before you call it nothing.

## Results that mislead

**Timeouts.** Most tools count a timeout as detected. An endless loop is a fair reason. A busy machine is not, and containers or real services make that likely. Repeat with one worker before you believe a group of timeouts. The mutation gate counts them as survivors, except for gremlins, where they are `no-verdict`.

**gremlins and its timeout.** gremlins leaves a mutant that times out outside its efficacy, so a longer limit turns missing results into real ones. This is the one timeout you may raise. Run with one worker first, then raise `--timeout-coefficient`, and give the value in the report.

**Flaky tests.** They falsify results in both directions: a random failure looks like a kill, and a random pass looks like a survivor. If many mutants in one file are suddenly killed, look at which test killed them.

**A dressed-up score.** Look for these in settings you inherit, and report them: excluded files that hold real logic, skipped tests, long timeouts, disabled operators, and tests that copy the formula from the code instead of stating the expected value.

## Cost

The time is about the number of mutants times the time of the tests each one runs. Tools that know which test covers which line run far fewer. For regular use, mutate only the changed lines in CI and run the full set at night.
