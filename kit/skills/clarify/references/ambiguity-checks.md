# Ambiguity checks

One test covers every class: could two able people, each working from this text alone, sensibly build different things? If you cannot name both results, or nobody could tell them apart, there is no finding.

A brief can have any shape. Point to a place by whatever it offers: a heading, a line, a decision's number.

## The eight classes

The most important class comes first. Use this order only to break ties between findings that would do equal harm. If a gap fits two classes, take the higher one.

| Class | How to notice it | How to close it |
|---|---|---|
| `conflicting-requirement` | Two statements cannot both hold, inside the brief or against an ADR or `AGENTS.md`. Compare each decision with each outcome: "guests can order" and "every order belongs to an account". | Show both lines and get a decision. Change or exclude the loser. If an ADR would lose, replacing it is a separate decision for the owner. |
| `under-specified-outcome` | Only the success case is described; nobody could check the result; a goal has no outcome. | Add a result someone can observe for the missing case, or exclude the goal. |
| `unmeasured-quality` | Speed, uptime, security, privacy or cost is a target without a number, or the number has no way to measure it: "search feels instant". | Give the number and how it is measured: where, under what load, over what period. Else a default. |
| `undefined-term` | A word of the field is used as if known, and the glossary lacks it. Two words for one thing count too. | Agree one sentence that says what it means and what it leaves out, and record it in the glossary. |
| `missing-actor` | An action has nobody who does or starts it, often behind a passive verb: "refunds are approved". Or a glossary role that this work affects gets nothing. | Name the glossary role and give it an outcome, or exclude it. |
| `scope-creep` | One item is larger than the declared work, and nothing says whether it belongs: an admin page inside "add a filter". | In: tie it to a goal and check the size again. Out: write that down. |
| `vague-term` | A word of degree, time or amount has no limit: "recent", "large", "a few". | Put a limit or a named criterion in its place, or a default. |
| `unstated-assumption` | The plan works only if some unwritten fact is true: how much data there is, that an account exists, that an integration works. | Check the fact and write it as context. If you cannot check it, mark it open with a default. |

## Cases that briefs often leave out

Ask each question where the work touches it. A silent brief is a finding only when the answer would change the build.

- **Existing data**: what happens to records made before this change?
- **Size**: what does an empty list show? What happens at a thousand times the usual amount?
- **Permission**: what does someone without access see: a refusal, or nothing at all?
- **Broken rule**: what happens to input that breaks a business rule?
- **Time**: whose time zone decides when a day or a deadline ends?
- **Repeats**: what if the same form or message arrives twice?
- **Two at once**: what if two people change the same thing?
- **Cancel**: when someone stops halfway, what is kept?
- **Failure**: who is told, and where?

## Not a finding

- The brief settles the point in other words than you would choose.
- The glossary or a named ADR gives the answer.
- The brief leaves the choice to the builder, or it is one of code structure that changes no result.
