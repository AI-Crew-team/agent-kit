# Slices of a shared item

One coordinator pushes the integration branch and merges into it, in build order. Contributors open their requests against that branch, so a slice never reaches the development branch or the hourly merge by itself.

## Report a slice

Put these lines in the description of the slice request, once the review of its last commit is done:

```text
Slice: ABC-18
Reviewed head: FULL_COMMIT
Door candidates: none
Door: two-way
Verdict: merge
```

`Door candidates:` is the output of `kit-bin/gates/door-candidates`. When it names files, a two-way door gives its reason: `Door: two-way (reason: <why a revert restores everything>)`. A new commit needs a new review and a new `Reviewed head:`.

## Check the slices

`kit-bin/stages/feature-docs cleanup ID REQUEST ABC-18=91 ABC-19=92` checks every slice before it stages the removal of the shared files. For each request it checks that:

- it is merged into the integration branch, in build order;
- its head is the reviewed one, with no open thread and no change requested;
- its checks passed on the host. A host without checks needs a pass on this machine from `kit-bin/checks/check-commit HEAD_COMMIT`, except where the pipeline is the check ([check-pipeline.md](check-pipeline.md)): there the pipeline of the item's own request decides, on its final head.

It then writes the review file that `/playtest` reads, unless one is there. A slice you leave out of the command was built on this machine, and its last local review must say `Verdict: merge`. A slice that `kit-bin/slices/slice-run` built is such a slice: its reviews are the `review-N.md` files of its slice folder. A verdict the autoloop accepted (`Verdict: merge (autoloop: ...)`) does not count for a shared item.

A missing check or review is run again. Nobody writes a pass by hand. A new coordinator runs all of this again from a fresh fetch.
