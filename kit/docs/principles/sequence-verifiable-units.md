# Sequence verifiable units

Ask of any slice: **which check proves it alone, before the next one starts?** No answer means the cut is wrong.

## Size

- Cut a narrow piece of behaviour end to end. "Export one report as CSV" can be checked; "all export tables" cannot.
- A small item that changes only scripts or config is one slice.
- For many similar edits, start from a passing check, then edit and check one at a time, also when a script edits. Do the first by hand, make the script reproduce it, then run it on the rest. It must be safe to run again.

## Order

- First comes what lets you judge the rest: a failing test before its fix, a removal before a reshape, a baseline before an optimisation.
- When slice A tightens a rule that slice B's files still break, B goes first, or the two become one slice. Otherwise A needs a temporary exception.

## Check

- Observe the behaviour or value itself. A clean compile, a file date, cached output or an agent's word is indirect evidence.
- If a check fails unexpectedly, test the check before you change code.

## Replace an interface

- You control every caller: move them and delete the old interface in one piece of work, with no permanent bridge. Outside consumers get a deprecation period instead.
- Build towards the final design. A bridge needs a named later slice that removes it.
- Every builder commit passes the project's check. If one slice cannot move everything, the old path works until the slice that deletes it.
- The test author moves tests to the new interface and deletes tests of removed internals, with a `Tests-removed: <reason>` trailer.
