# Fix root causes

Ask of any fix: **is the bad-looking state allowed to occur?** If yes, handle it where it failed. If no, a guard there hides the code that produced it.

## Find the cause

1. Make the failure happen on demand before you change anything.
2. Walk back from the error to the first wrong decision: the earliest point where the code chose wrongly, or met a valid case nobody had provided for. It is often in a different file from the error.
3. When reasoning stalls, stop guessing. Log or inspect the real values along that path.

For a hard bug, use the `diagnosing-bugs` skill.

## Judge a fix

An invoice page crashes because `invoice.customer` is null.

- Every invoice must have a customer: `invoice.customer?.email ?? ""` is wrong. The page loads and the reminder goes to nobody. Fix the import that saved the invoice without one, and repair the saved rows.
- Guests may buy without an account: null is legal, so the page should handle it.

Suspect a new null check, retry loop, swallowed exception, clamped value, dropped record or fixed delay (a workaround in `kit-docs/finish-line.md`). Accept it only when you can name the legal state it handles, such as a remote service that times out.

Then search for the same mistake elsewhere and correct it there too. If the diagnosis took long digging, suggest one cheap permanent log line or metric that would have shown the cause.

## After two failed fixes

If two attempts rested on the same assumption, do not write a third.

1. State the assumption in one sentence: "the cache is cleared before the read".
2. Pick an observation that comes out differently if it is false, and make it.
3. List which cases fail, not only how many. If every failure is a user in one time zone, start there.
