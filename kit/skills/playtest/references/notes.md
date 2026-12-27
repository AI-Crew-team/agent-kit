# Write the notes

The notes are one plain JSON file, `<out>/overview-<n>.notes.json`. The checker copies them into the report, or refuses them and says why. Write them after you have read the whole diff.

## A complete example

A tool library changes its return desk. The author's description has three sentences:

> When a tool comes back, hold it for the first member in the queue.
> A tool nobody is waiting for goes back on the shelf as before.
> Send the member a text message when the hold starts.

The diff adds `src/queue/next-member.js`, changes `src/returns/return-tool.js` and changes its test. The checker accepts this file:

```json
{
  "whatItDoes": "Returning a tool now looks at its waiting queue. The first member without an overdue tool gets a hold of two days. With no such member, the tool goes on the shelf.",
  "why": "hold it for the first member in the queue",
  "plain": {
    "summary": "Until now, a returned tool went straight back on the shelf, even if someone was waiting for it. Now it is set aside for a waiting member for two days. If nobody can take it, it goes on the shelf as before.",
    "ideas": [
      { "title": "The queue decides", "text": "A return now checks who is waiting, instead of leaving the tool for whoever walks in first." },
      { "title": "Late borrowers are passed over", "text": "A member who still has an overdue tool is skipped, and the next person gets the hold." }
    ]
  },
  "attention": {
    "level": "high",
    "whatHappened": "A returned tool can now be held for a waiting member.",
    "why": "It decides who gets a scarce tool, and it skips some members although the author wrote that the first one gets it.",
    "file": "src/queue/next-member.js", "line": 2, "code": "!member.hasOverdueTool"
  },
  "explains": [
    { "quote": "When a tool comes back, hold it for the first member in the queue.", "files": ["src/returns/return-tool.js", "src/queue/next-member.js"] },
    { "quote": "Send the member a text message when the hold starts.", "files": [] }
  ],
  "claims": [
    { "quote": "A tool nobody is waiting for goes back on the shelf as before.", "file": "src/returns/return-tool.js", "line": 8, "code": "'on shelf'", "note": "Return a tool with an empty queue. The first test does this. No test covers a queue where every member is overdue." }
  ],
  "items": [
    { "severity": "high", "file": "src/queue/next-member.js", "line": 2, "code": "queue.find((member)", "title": "Should an overdue member lose their turn?", "why": "The description says the first member in the queue. This line skips a first member who has an overdue tool. Ask the author which rule the desk wants." },
    { "severity": "medium", "file": "src/returns/return-tool.js", "line": 3, "code": "HOLD_DAYS = 2", "title": "Two days is a choice the author did not mention", "why": "Compare it with the hold period printed on the membership card. Then find what ends the hold, since nothing in this change does." }
  ],
  "chapters": [
    { "title": "Who is next", "description": "The rule that picks one member from the queue.", "files": ["src/queue/next-member.js"] },
    { "title": "What happens at the return desk", "files": ["src/returns/return-tool.js"] }
  ],
  "fileNotes": {
    "src/returns/return-tool.js": "**A return now ends in a hold or on the shelf.**\n- `nextMember` picks who gets the hold.\n- The hold stores two days as a number, with no end date."
  },
  "shape": [
    { "title": "A returned tool, before and after", "kind": "schema", "lang": "diff", "code": "  heldBy: null\n- status: 'on shelf'\n+ status: 'on hold' | 'on shelf'\n+ hold?: { memberId, days }" }
  ]
}
```

The empty `files` list is the most useful line in it: the author promised a text message, and no code sends one. The test file is missing on purpose, because it takes the reason and the chapter of the code it tests.

A trivial change needs far less:

```json
{
  "whatItDoes": "Corrects the opening hours in the return desk notice.",
  "plain": {
    "summary": "The notice gave the old Saturday closing time. It now says four o'clock. Nothing else about returning a tool changes.",
    "ideas": [
      { "title": "One wrong time", "text": "The desk already closed at four on Saturdays. Only the notice was out of date." },
      { "title": "Same rules as before", "text": "Members return tools in the same way and at the same desk." }
    ]
  },
  "attention": { "level": "low", "whatHappened": "One line of a notice was corrected.", "why": "It changes the words on one screen and no behaviour." },
  "explains": [{ "quote": "Show the Saturday closing time as 16:00", "files": ["src/returns/notice.js"] }]
}
```

## Fields and limits

Limits are in characters. An unknown key is ignored without a message, so check the spelling when something is missing from the page.

| Field | Required | Content |
|---|---|---|
| `whatItDoes` | yes | your reading of the change, 1 to 600 |
| `explains` | when the intent is known and some file is not folded | one or more `{ quote, files }`; `files` may be empty |
| `plain` | no, but a gap draws a warning | `summary` 1 to 500; `ideas`: 2 to 4 of `title` 1 to 60 and `text` 1 to 240 |
| `attention` | no | `level`, `whatHappened` 1 to 240, `why` 1 to 320, and a location unless the level is `low` |
| `why` | no | the author's motive, quoted, at most 400 |
| `points` | no | at most 6 strings, each 1 to 240 |
| `chapters` | no | at most 6 of `title` 1 to 80, `description` at most 240 (optional), `files` (always give it) |
| `claims` | no | `quote`, `note` at most 400, and a location if there is one |
| `items` | no | at most 8 of `severity`, `title` 1 to 140, `why` 1 to 500, and a location |
| `fileNotes` | no | path to text, each at most 700 |
| `shape` | no | at most 3 of `title` 1 to 80, `kind`, `lang` (default `text`), `code` at most 30 lines |
| `diagrams` | no | at most 2 of `title` 1 to 80, `kind`, `mermaid` at most 40 lines, `caption` at most 240 (optional) |
| `changeMap` | no | `false` hides the computed file map |

A quote is at least 4 characters, copied exactly from a text in the report's `intent.sources`, with its capitals, punctuation and backticks. Only spaces and line breaks may differ. Each source is cut at 20,000 characters, so later text cannot be quoted.

`points` may link to code: `[the hold period](src/returns/return-tool.js:3)`. The path must be in the diff, and the line must be an added or unchanged line, by its new number. The same links work in `whatItDoes`, file notes, descriptions and captions, but nobody checks them there.

## Point at a line

`attention`, `items` and `claims` share four keys:

- `file`: a path in the diff. For a renamed file, the new path.
- `line`: a number, without quotation marks.
- `side`: `new` (the default) for an added or unchanged line, `old` for a removed one with its old number.
- `code`: at least 3 characters copied from that line. It proves that you mean this line and did not miscount.

Take all of them from the report. This prints side, number and text of each line of one file:

```sh
node -e 'const [r, p] = process.argv.slice(1); const f = JSON.parse(require("fs").readFileSync(r, "utf8")).files.find((x) => x.path === p); for (const h of f.hunks) for (const l of h.lines) console.log(l.t === "del" ? "old" : "new", l.n ?? l.o, l.s)' <report> <path>
```

Only lines inside a hunk can be used. For a problem elsewhere, choose the changed line that causes it.

## Set the attention level

Judge after reading. A small diff titled "tidy up" can remove a permission check.

| Level | Use it when |
|---|---|
| `critical` | live code will very probably harm money, access or saved data, or destroy what cannot be recovered; or anyone can reach a money or data operation without an access check |
| `high` | it could affect money, access, saved data or who receives something scarce; the code disagrees with the author; or something is hidden, such as a disabled test that covered this code |
| `medium` | behaviour changes and the harm is contained, or serious code is not connected to anything yet |
| `low` | renames, layout, tests alone, an ordinary dependency update |

- Between two levels, take the upper one and say why.
- Code that nobody calls drops one level. Say what happens once it is connected. Its pointers keep their own severity.
- A wrong amount on a screen, with no money moving, is `medium` at most.
- A dependency update is `medium` when it has a major step, a higher minimum runtime, a new package or a new install script.
- A draft keeps its level. Mention that it is a draft.

## Explain it to someone who does not program

`plain` is what most readers see first. Say how it was, how it is now, and what a user will notice. Then give two to four separate ideas. If two ideas need each other to make sense, they are one.

Write chapter titles and the first line of each file note for the same reader, although the checker does not enforce it there.

### What the plain gate refuses

In `plain`, any sign of code is refused, in the summary and in each idea's title and text:

| Refused | Example | Write instead |
|---|---|---|
| a backtick, or a word with an empty call | `save()` | "saving a loan" |
| a path or a source file name | `src/greet.js`, `greet.js` | "the greeting" |
| words joined by an underscore | `HOLD_DAYS` | "the hold period" |
| a name with a capital inside | `nextMember`, `UserService` | "the next person waiting" |

Acronyms, names such as Node.js, iOS and macOS, and common brands such as GitHub, JavaScript and PayPal are accepted. Another brand with a capital inside is refused, so describe the product.

## Connect the author's words to the files

Split the author's text into the separate things it says were done. For each, give the exact words and the files whose main change they explain.

- If the title and the description say the same, quote the more specific one. A title with no files is fine.
- If nothing in the diff matches the words, give an empty list.
- Name a test only if no changed code file is its partner, or if the author wrote about tests.
- If a file does the stated thing and something more, connect it and add a pointer to the extra part.
- A quote about a rename may name the folded files. Other folded files need no reason.
- If no words fit a file, leave it out. The page lists it as a file without a reason.

**When the intent is `UNKNOWN`,** leave `claims` empty, since any entry is refused, and leave out quotes. Say in `whatItDoes` what the code does, not what it was for. In your report, suggest asking the author for one sentence of purpose.

## List the author's promises

A claim is a statement that a test or a look at the code could disprove: "nothing else changes", "can be run twice", "adds no packages". A title that promises a result counts. "Adds a queue" describes the work, so it does not.

List promises that hold as well as broken ones. In `note`, say how to check it and what already does. If the code contradicts one, add a `high` item on the same line. A promise with no single line may leave out the location, or give `file` alone.

## Choose the pointers

`items` are what a person must not miss. Look for:

- code that contradicts the author, and decisions the author did not mention
- a missing permission check or input check, or a secret that could reach a log
- an edge case with no test, or a comment that promises what the code does not do

`high` means a possible effect on money, access, saved data or something scarce, or a broken promise. `medium` means unannounced behaviour, or something that deserves a test. `low` is for small matters. A `high` item also moves its file to the front of the reading order, so use it with care.

Say what to check and where. Do not announce a conclusion:

- Weak: "The reminder job is unreliable."
- Useful: "What does a second run send? The loan is marked only after the message goes out. Stop the job between the two, start it again and count the messages."

The first asks the reader to trust you. The second can be answered in five minutes.

Skip what the compiler, linter or CI reports. In a dependency update, look at what CI cannot judge: indirect major steps, install scripts, a new owner, tools whose results may shift. To add to a script fact, point at the place that suffers from it. Eight is the limit, not the goal.

## Order the chapters

Put them in the order a person should learn the change: usually the central rule, then what uses it, then the rest. One or two are enough for a small change. Without chapters, the page groups files by the reading order.

With any chapter, every file that is not folded must appear exactly once. A paired test may be left out, and is placed after its code. A folded file is refused.

## Draw only what words cannot carry

**A structure view** (`shape`) is a short sketch of calls, fields or files. Its `kind` is `call-tree`, `schema`, `types`, `pseudocode`, `component-tree`, `file-tree` or `contract`. Use `"lang": "diff"` to show an old and a new form. Leave it out for renames and version updates.

**A diagram** earns its place when several parts interact, a life cycle changes or relations change. Never show the same flow both ways.

| The reader asks | `kind` | First line |
|---|---|---|
| Who sends what to whom, and when? | `sequence` | `sequenceDiagram` |
| Which states exist, and what moves between them? | `state` | `stateDiagram-v2` |
| How do the tables relate? | `er` | `erDiagram` |
| Where does the path split? | `flowchart` | `flowchart` and a direction, such as `flowchart TD` |
| How do the types relate? | `class` | `classDiagram` |

- Put nothing before the first line. Keep to about eight participants, named as in the code. Show real numbers when the number is the point.
- A flowchart or state diagram needs two nodes and a connection, a sequence needs a message with text (`Desk->>Queue: who is next?`), and an `er` diagram needs an entity.
- Set `changeMap` to `false` when the computed map only repeats your chapters.

## Write it clearly

Follow `kit-docs/unslop.md`. For the page, also:

- Open each file note with one bold sentence that a reader could stop after. Then use `- ` bullets. Headings and numbered lists do not work there.
- Give each sentence one idea, and explain a technical term where it first appears.
- Keep quotes and code names exact, even when their wording is poor.

## When the checker refuses

Your own text may not pass judgement on the change. These are refused as whole words in any letter case: "LGTM", "nothing to review", "no need to review", "safe to ignore", "looks good", "looks safe", "looks fine", "looks correct", "looks harmless", "is", "are", "seem" or "seems" before "safe" or "harmless", "safe to merge", "ready to merge", "approve", "approves", "approved", "good to go", "ship it", "no issues", "nothing to worry", "exploitable", "is secure", "verified safe". Quotes, `code` fragments and structure views are exempt. Backticks do not help. When the change itself is about approvals, write "accept" or "sign off".

| Cause | Correction |
|---|---|
| `line` is a string | write `8`, not `"8"` |
| the line is outside the hunks | take a line that the command above prints |
| the line is a lone brace | use a neighbour with at least 3 characters |
| a removed line with `side` left out | add `"side": "old"` and use the old number |
| the quote is not found | copy it again from `intent.sources`; do not repair its spelling |
| a file is in no chapter, or in two | list each file once, and leave folded files out |
| a phrase of judgement | say what you saw or what to check |
| a flowchart is called empty | put spaces round the arrow: `A --> B` |

Lines that begin `warn:` do not block, but fix them: they mean a missing `plain`, or a file note over 160 characters without bullets.
