# Skill lint

`kit/bin/checks/check-skill.mjs` finds the defects in a skill that need no judgment. Run it while you write a skill, then test the trigger by hand, because no program can tell whether an agent will pick the skill.

```sh
node kit/bin/checks/check-skill.mjs path/to/my-skill
```

It only reads files. Findings come one per line, then a summary such as `OK (2 WARN)`.

- `FAIL`: the skill is broken or must not be shared as it is. Fix it.
- `WARN`: probably a weakness. Fix it, or be able to say why it is right here.

| Exit code | Meaning |
|---|---|
| 0 | No `FAIL`. There may be warnings |
| 1 | At least one `FAIL`, or the check could not read something |
| 2 | Wrong arguments |

`kit/bin/doctor` runs the same check on every kit skill and on the brain skills a profile links. It fails on a `FAIL` and only counts the warnings, so run the command above to read them. In the kit's own repo, a commit checks only the kit skills that have a staged file.

## What it checks

Work from the top. The name and description decide whether the skill is found at all, so fix them before the body.

| Check | Level | Repair |
|---|---|---|
| The folder has a `SKILL.md` that opens with a closed `---` block | FAIL | Add the file, or the missing `---` line |
| Every `.md` file can be read | FAIL | Remove or repoint the dangling link, or fix the permission |
| `name` is present, at most 64 characters, in lowercase letters, digits and single inner hyphens | FAIL | `PDF_Export` becomes `pdf-export` |
| `name` equals the folder name | FAIL | Rename whichever one people do not type yet |
| `description` is present | FAIL | Say what the skill does, then when to use it |
| `description` and `when_to_use` together have at most 1536 characters | FAIL | Claude Code cuts the rest from its listing, so triggers at the end are lost. Cut the workings, keep the triggers |
| `description` has at most 1024 characters | WARN | The Agent Skills format allows no more, and other tools may refuse it |
| `description` has at least 80 characters | WARN | Name the object and the result: "Exports invoices to PDF", not "Helps with invoices" |
| `description` says "use when", or "use" with "before", "after" or "for" | WARN | Add the words people really type |
| `disable-model-invocation` is spelled `true` | WARN | Claude Code takes `yes`, `on` and `1` too, but other kit checks look for `true` |
| The body has at most 500 lines | FAIL | Split the skill, or move detail into `references/` |
| The body has at most 150 lines | WARN | Move out what only one step needs, and have that step name the file |
| A heading begins with "Gotchas" | WARN | List traps that really happened. Do not invent some to silence this |
| "Done when" stands somewhere | WARN | End each step with a result the agent can observe. One mention passes, so this is only a hint |
| No `TODO`, `TBD` or `FIXME` in the prose | FAIL | Finish the line or delete it. To write about the marker, put it in backticks |
| No instruction that names no action, such as "make sure" | WARN | "Make sure the build works" becomes "Run the build. Stop if it exits above 0" |
| Linked files exist | FAIL | Fix the path. It may start from the linking file or from the skill folder |
| A file in `scripts/` that the text calls directly has its executable bit | WARN | `chmod +x` it, or write the call as `bash scripts/x.sh` |
| `share` stands under `metadata` | WARN | Indent it. This check ignores it at the top level |
| A shared skill names no tracker, code host, project of the owner or private word | FAIL | Write "the project's tracker" or "change request" |

The 1536 cap comes from [Claude Code's skill page](https://code.claude.com/docs/en/skills), and the name rules and the 1024 limit from the [Agent Skills specification](https://agentskills.io/specification). Both advise under 500 lines. The limits of 80 and 150 are the kit's own guesses, so they only warn.

A typed-only skill (`disable-model-invocation: true`) may have a short description with no trigger phrase, because only people read it.

### Where it looks

- The checks for markers and empty instructions skip fenced code, inline code and text in double quotes.
- The link check reads every `.md` file outside hidden folders and `node_modules`. It covers Markdown links, reference definitions, and code spans that begin with `scripts/`, `references/`, `examples/`, `assets/` or `templates/`.
- The link check takes other relative paths for files of the project the skill works on, unless they begin with `./` or `../` or end in `.md`. It skips URLs, `~/` paths, `file:12` references and placeholders such as `<name>.md`.
- The naming check reads only `SKILL.md`, and only when `metadata.share` is `yes`. Read `references/` and `scripts/` yourself before you share the skill.

## Name lists

The trackers and code hosts are listed in the program. A shared skill may still name a code host in three places: the address of the kit's own repository, one line that explains "change request" by its names on two hosts, and `scaffold`, which asks the person which host to use. Case does not matter, except for the two whose names are ordinary English words: those count only with a capital. You can add two lists of your own:

| List | File | In the output |
|---|---|---|
| Your projects | `$BRAIN_DIR/lint/project-names.txt` | The name is printed |
| Private words | `$AGENT_KIT_DENYLIST`, or `~/.config/agent-kit/name-denylist.txt` | Never printed. You get the line number, and `[private]` stands in for the word in every other finding |

Write one name per line. Blank lines and lines that begin with `#` are skipped. A name matches as a whole word in any letter case, so an ordinary word on a list will hit ordinary sentences. A missing list means no names.

## What it cannot tell

A clean result says nothing about these:

- Is the procedure right? Follow it once on a real case.
- Is a step missing? Give it to a session that has not seen your work, and note where it guesses.
- Does the description win the right requests? Test the trigger.

## Test the trigger

Do this before you install the skill, and again each time the description changes. Skip it for a typed-only skill.

1. Put the skill in the `.claude/skills/` folder of a scratch project.
2. Write three requests the way a person would ask, without the skill's name. For a skill that exports invoices: "send me March's bills as PDFs".
3. Write one unrelated request that shares a word with the skill, such as "why is this invoice total wrong?".
4. Open a new session for each request. An old session has already seen the skill, so its answer proves nothing.
5. The test passes when all three load the skill and the fourth does not.

`kit/skills/write-great-skill/scripts/fires.sh` does steps 4 and 5 through the `claude` command. Each request is a run on your account:

```sh
fires.sh export-invoices "request 1" "request 2" "request 3" --not "request 4"
```

When a request misses, add its words to the start of the description. When the fourth request loads the skill, narrow the description or say what the skill is not for. Record the misfire in the skill's own Gotchas, then run all four again.

After some weeks, `kit/bin/insights/skill-usage` lists the installed skills nobody has used. Check the trigger of each one first. If the trigger works, ask whether you still need the skill.
