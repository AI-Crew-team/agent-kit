# Skill template

Copy the parts you need and fill every `<slot>`. Delete each section, file and folder that stays empty: an agent reads an empty heading as something it has failed to find.

## Folder

```text
<name>/
  SKILL.md              always
  scripts/<action>.sh   work that is the same every time
  references/<topic>.md material for one step, or for one case
  assets/<file>         files the skill copies into its result
  agents/openai.yaml    only for a person-only skill that Codex also gets
```

Name a script after what it does.

## SKILL.md

```markdown
---
name: <name, same as the folder>
description: "<Job>. Use when <situations, in the words people type>. Not for <nearest request> (<skill that takes it>)."
---

# <Job as a title>

<What this produces, for whom.> It stops at <the last thing it does>; <who> does <what comes after>.

`<skill-dir>` is the folder that holds this file.

## Steps

1. **<Collect or prepare>.** Run `<skill-dir>/scripts/<action>.sh <input>`. It prints <what>. If it stops with <message>, <repair>. Done when <file or output that must exist>.
2. **<Decide>.** Choose <option A> when <sign you can see>, otherwise <option B>. If <unusual case>, read [<topic>](references/<topic>.md) first. Done when <choice is written down, and where>.
3. **Ask.** Run `<skill-dir>/scripts/<send>.sh <input>` without a flag. Show the person its preview and wait for a yes. A yes covers this preview only; if the input changes, ask again.
4. **<Send, publish or change>.** Run the same command with `--<act>`. Done when <a check of the target itself, not the script's own message>.

## Gotchas

- Never <forbidden outcome>. <What to do instead.>
- <What you see>: <cause>. <Repair.>
```

Add to the frontmatter only what applies:

- Person-only: `disable-model-invocation: true`, and a description of one plain line.
- A skill in the kit repo: `metadata:` with `origin: own`, `licence: MIT` and `share: yes`.

If the skill depends on the version of a tool, write that version beside the command, with the command that prints the installed one. Other skills need no such line.

## Script that affects something outside the working copy

The order matters: everything that can refuse comes before the preview, and the preview comes before the flag is read. So a preview that succeeds has already passed every check the real run will make.

```bash
#!/usr/bin/env bash
set -euo pipefail

readonly EXIT_USAGE=2 EXIT_NOT_READY=3
readonly ACT_FLAG="--<act>"

usage() {
  cat <<TEXT
usage: <action>.sh <input> [$ACT_FLAG]
<What it does, and to which system.>
Without $ACT_FLAG it shows what would happen and changes nothing.
TEXT
}
wrong_use() { echo "$1" >&2; usage >&2; exit "$EXIT_USAGE"; }
not_ready() { echo "Not ready: $1. To repair: $2" >&2; exit "$EXIT_NOT_READY"; }

input=""; act=no
for arg in "$@"; do
  case "$arg" in
    -h|--help) usage; exit 0 ;;
    "$ACT_FLAG") act=yes ;;
    -*) wrong_use "Unknown option: $arg" ;;
    *) [ -z "$input" ] || wrong_use "Only one input is accepted"; input="$arg" ;;
  esac
done
[ -n "$input" ] || wrong_use "The input is missing"
[ -f "$input" ] || wrong_use "No such file: $input"

echo "Checking the starting state"
# These only read, so they run for real in a preview too.
command -v "<tool>" >/dev/null || not_ready "<tool> is not installed" "<how to install it>"
"<tool>" "<read-only status command>" >/dev/null || not_ready "<what is wrong>" "<command that repairs it>"

echo "Will <act>: $input"
echo "Target: <where it goes, read from the tool and not typed here>"

if [ "$act" = no ]; then
  echo "This was only a preview. Nothing was changed. To do it, add $ACT_FLAG."
  exit 0
fi

echo "Doing it now"
"<tool>" "<command that acts>" "$input"
echo "Done. Check it with: <read-only command that shows the result>"
```

A script that only changes files in the working copy needs no flag. Keep its input and starting-state checks.
