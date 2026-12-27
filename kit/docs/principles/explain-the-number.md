# Explain the number

Ask of any figure: **what holds it where it is, and how do I know?** Without an answer, it is an observation, not a result to act on.

## Before the run

1. Write down the decision that depends on the figure, and the outcome that would change it. If none would, skip the run.
2. Run the same setup several times. If identical runs differ by more than the effect you look for, the result decides nothing. Steady the setup or stop.

## Understand it

Find the limiter (CPU, disk, a lock, one function) in profiler or counter data captured during the run. Reading the source gives only a guess.

Then rule these out with evidence:

- Requests failed, or work was cached or skipped.
- The changed path never ran.
- The part you changed is too small to move the total.
- The difference is random variation.
- One side was badly configured. Tune both with equal care.
- The load does not resemble real use.

For an agent or model evaluation, read the transcripts. Check that every trial attempted the task, that the difference survives repeated trials and other models, and that the scenario is worth measuring.

## Report it

Give the figure, the runs, the variation and the limiter together.

- Wrong: "Search is 26% faster."
- Right: "Search p95 fell from 420 ms to 310 ms. 10 runs per side, spread 15 ms, same data, no failed requests. The profiler shows disk reads as the limiter before, JSON encoding after."

If you do not know the limiter, write "limiter unknown".

## Limit

A rough figure is enough when the decision survives a large error. If a job takes 2 seconds and its limit is an hour, one run will do.
