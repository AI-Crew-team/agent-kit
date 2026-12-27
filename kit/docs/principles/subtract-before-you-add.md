# Subtract before you add

Ask of any addition: **what could this change have removed, or not written, and still met its spec?**

Take out what is unused, duplicated or only a placeholder first, then build on what is left. The addition gets smaller, and the reviewer reads the removal by itself.

Look for these signs in the diff:

- A new helper beside an old one that does the same job.
- An option or parameter that every caller leaves at its default.
- A branch no caller can reach, or a check for a case that neither the spec nor a known failure names.
- An old path still present after its last caller moved.
- A new export that only its own file or its test uses.
- A document that only points to another one, or a prompt line that changes nothing the agent does.

Example: a change needs prices without cents.

- Wrong: add `formatPriceShort` next to `formatPrice`, plus a `locale` option "for later".
- Right: find that `formatPrice` already has an unused `style` parameter, replace it with `showCents`, and add no second function.

To prove something is unused, search for callers, including config, templates and names built at run time. Code that outside users can call is not unused because this repo never calls it.

## Limit

This is no licence for unrelated cleanup, or for a deletion that needs the owner's approval. In a review, report a removal missed inside the change. Any other find follows `kit-docs/finish-line.md`.
