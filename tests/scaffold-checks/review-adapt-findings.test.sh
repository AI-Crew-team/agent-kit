#!/usr/bin/env bash
# A fault a review found in /scaffold: a run that leaves findings no baseline can hold says "Done", and a second run leaves
# them out. With it, the request that adopts the checks.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly LAST_LINES=20
readonly MERGE_ADVICE='git merge |[Mm]erge it'
readonly DONE_WORD='(^|[^A-Za-z])Done([^A-Za-z]|$)'

# --- findings no baseline can hold --------------------------------------------------------------------------------------------
# unsolved LABEL TEXT...: the adapt does not say "Done"; its last lines name each finding and say that the check fails
unsolved() {
  local label="$1" last text; shift
  last="$(tail -n "$LAST_LINES" <<<"$out")"
  no_ "$label: it does not say Done" grep -qE -- "$DONE_WORD" <<<"$out"
  for text in "$@"; do matches "$label: the last lines name $text" "$text" "$last"; done
  matches "$label: the last lines say the check fails" '[Ff]ail' "$last"
}
# again LABEL TEXT...: a second run of an adapted project says them again, and advises the merge only behind them
again() {
  local label="$1" text before; shift
  adapt
  exits "$label, second run" "$EXIT_DONE"
  for text in "$@"; do matches "$label, second run: it names $text" "$text" "$out"; done
  matches "$label, second run: it says the check fails" '[Ff]ail' "$out"
  before="${out%%"$1"*}"
  no_ "$label, second run: no merge is advised before the findings" grep -qE -- "$MERGE_ADVICE" <<<"$before"
}
repo go-tools; put go.mod 'module demo'; put main.go 'package main'; put tools/package.json '{"name":"tools"}'
put tools/gen.py 'pass'; commit; adapt_answers committed '.profile = "go-server"'
adapt
unsolved "a Go project with Python tools" 'tools/package\.json' 'python'
again "a Go project with Python tools" 'tools/package.json' 'python'
# the findings are read from the project, not from a stored text: once solved on the kit's branch, they are gone
on_kit_branch "solved findings"
git -C "$P" rm -q -r tools; git -C "$P" commit -q -m 'chore: remove the tools'
adapt
exits "solved findings, second run" "$EXIT_DONE"
no_ "solved findings, second run: the removed tools are not named" grep -qF 'tools/package.json' <<<"$out"
no_ "solved findings, second run: it does not say the check fails" grep -qE -- 'check fails' <<<"$out"

repo go-private; put go.mod 'module demo'; put main.go 'package main'; put tools/package.json '{"name":"tools"}'
put tools/gen.py 'pass'; commit; adapt_answers private '.profile = "go-server"'
adapt
unsolved "private, a Go project with Python tools" 'tools/package\.json' 'python'
again "private, a Go project with Python tools" 'tools/package.json' 'python'

# --- the request that adopts the checks ---------------------------------------------------------------------------------------
# it changes agent-kit.json, so a person merges it, also where the hourly merge is on
readonly PERSON_MERGES='[Pp]erson[a-z ]* merges|[Mm]erged by a person'
for merge in on off; do
  repo "adopting-$merge"; put src/app.sh 'echo hello'; commit
  adapt_answers committed ".code_host = \"github\" | .auto_merge = \"$merge\""
  adapt
  exits "adopting, hourly merge $merge: adapt" "$EXIT_DONE"
  matches "adopting, hourly merge $merge: the hand-over says a person merges it" "$PERSON_MERGES" "$out"
done

repo outside; put web/package.json '{"name":"web","private":true}'; put web/src/main.js 'export {};'
put server/pyproject.toml '[project]'; put server/src/demo/app.py 'pass'; put tools/gen.py 'pass'
put agent-kit.json '{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'; commit; adapt_answers committed
adapt
unsolved "source outside the parts" 'tools' 'outside'
exit "$fails"
