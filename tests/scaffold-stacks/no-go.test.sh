#!/usr/bin/env bash
# /scaffold on a machine with no `go`, for a new and for an adapted Go project: `check` does not call the literals check,
# the hand-over gives the reason and the step that adds it, with the wrap of the command that is there, and the step,
# followed as printed once go is there, leads to a passing check and passing project checks.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/stacks.sh
source "$(dirname "$0")/lib/stacks.sh"
readonly LITERALS_WORD='code-checks.mjs literals' EXIT_HOOK=3
readonly PLACEHOLDER='<the command that is there>'
readonly WRAP=' && (\n<the command that is there>\n)'
readonly FORM_PATTERN='(bash|node) .*<the command that is there>[^)]*\)'
readonly RECORD_PATTERN='run `([^`]*--update-baseline)` in the project'

# the go stub serves the Go row's generator only
mkdir -p "$tmp/gostubs"; mv "$stubs/go" "$tmp/gostubs/go"

# hide_go: every folder of PATH that holds go is replaced by one with links to all else in it
hide_go() {
  local folder entry shadow path="" folders n=0
  IFS=: read -r -a folders <<<"$PATH"
  for folder in "${folders[@]}"; do
    if [ -x "$folder/go" ]; then
      n=$((n + 1)); shadow="$tmp/shadow/$n"; mkdir -p "$shadow"
      for entry in "$folder"/*; do
        case "${entry##*/}" in go | gofmt) ;; *) ln -s "$entry" "$shadow/${entry##*/}" ;; esac
      done
      folder="$shadow"
    fi
    path="$path${path:+:}$folder"
  done
  PATH="$path"
}
readonly WITH_GO="$PATH"
hide_go
no_ "no go on PATH" command -v go

# left_out LABEL: the hand-over in $out, kept in handover, and the project as it is
left_out() {
  local step
  handover="$out"
  is "$1: no literals call" 0 "$(times "$(check_line)" "$LITERALS_WORD")"
  no_ "$1: no literals baseline" test -e "$P/$LITERALS_BASELINE"
  same_folder "$1" lint "$P/scripts/lint"
  matches "$1: the hand-over says the check is left out, and that go is missing" \
    'literals check is not in .check.*(^|[^A-Za-z])go([^A-Za-z]|$)' "$handover"
  step="$(grep -E 'To add it: ' <<<"$handover" | head -n 1)"
  matches "$1: the step says to install go" '[Ii]nstall [^`]*(^|[^A-Za-z])[Gg]o([^A-Za-z]|$)' "$step"
  no_ "$1: the step does not send a Go project to oxlint" grep -qF oxlint <<<"$step"
  contains "$1: the step shows the wrap" "$LITERALS_WORD .$WRAP" "$handover"
  check_passes "$1"
}
# follow LABEL: with go there, the printed command is run and the printed check set, word for word
follow() {
  local line record="" form="" escaped decoded
  while IFS= read -r line; do
    if [[ "$line" =~ $RECORD_PATTERN ]] && [[ "$line" == *"$LITERALS_WORD"* ]]; then record="${BASH_REMATCH[1]}"; fi
    if [[ "$line" =~ $FORM_PATTERN ]] && [[ "$line" == *"$LITERALS_WORD"* ]]; then form="${BASH_REMATCH[0]}"; fi
  done <<<"$handover"
  [ -n "$record" ] && [ -n "$form" ] || { fail "$1: no command or no form to follow in: $(head -c "$SHOWN_BYTES" <<<"$handover")"; return; }
  [[ "$form" == *"$PLACEHOLDER"* ]] || { fail "$1: the printed form lacks the placeholder: $form"; return; }
  (
    export PATH="$go_root/bin:$PATH"
    cd "$P" && bash -c "$record"
  ) >"$tmp/step.log" 2>&1 || fail "$1: '$record' failed: $(head -c "$SHOWN_BYTES" "$tmp/step.log")"
  escaped="$(jq -cn --arg c "$(key .check)" '$c')"; escaped="${escaped#\"}"; escaped="${escaped%\"}"
  decoded="$(printf '"%s"' "${form%%"$PLACEHOLDER"*}$escaped${form#*"$PLACEHOLDER"}" | jq -r .)" || fail "$1: the form is no JSON string: $form"
  jq --arg c "$decoded" '.check = $c' "$P/agent-kit.json" >"$tmp/adapter" && cp "$tmp/adapter" "$P/agent-kit.json"
  git -C "$P" add -A; git -C "$P" commit -q -m 'add the literals check' || fail "$1: nothing to commit"
  PATH="$go_root/bin:$PATH"
  check_passes "$1, after the step"
  all_checks_pass "$1, after the step" "$P"
  put extra.go 'package main' '' "func extra() int { return $MAGIC }"; git -C "$P" add -A
  run_check
  [ "$rc" != "$EXIT_DONE" ] || fail "$1, after the step: a value written in place passes"
  git -C "$P" rm -q -f extra.go
  hide_go
}

# a new project: the Go row's `go test` needs go, so the check of this one is `true`
row_answers new "$ROW_GO" server '.check = "true"'
printf 'PATH=%q:$PATH %s\n' "$tmp/gostubs" "$G" >"$tmp/gen/with-go.sh"
jq --arg g "bash $tmp/gen/with-go.sh" '.generator = $g | .needs = []' "$A" >"$A.new" && mv "$A.new" "$A"
built "new, no go"
if [ "$rc" = "$EXIT_DONE" ]; then left_out "new, no go"; follow "new, no go"; fi

# named_again LABEL: one more run of the same command; it ends with exit 0 and names what was left out
named_again() {
  adapt
  exits "$1: the run finishes" "$EXIT_DONE"
  matches "$1: the omission is named" 'literals check is not in .check' "$out"
  matches "$1: the step is named" 'To add it: install [^`]*(^|[^A-Za-z])[Gg]o([^A-Za-z]|$)' "$out"
}
go_repo() { repo "$1"; put go.mod 'module demo' '' "$GO_DIRECTIVE"; put main.go 'package main' '' 'func main() {}'; commit; }

# stopped after the kit's files were written, in the private layout, and resumed
go_repo resumed
adapt_answers private '.profile = "go-server"'
export SCAFFOLD_FAIL_AFTER=kit-files
adapt
unset SCAFFOLD_FAIL_AFTER
exits "resumed, no go: the stop" "$EXIT_HOOK"
named_again "resumed, no go"
no_ "resumed, no go: no literals baseline" test -e "$P/private/$LITERALS_BASELINE"

# an old check that only prints the call makes none
go_repo echoed
adapt_answers committed ".profile = \"go-server\" | .check = \"echo node scripts/lint/$LITERALS_WORD .\""
adapt
exits "an echoed call, no go: adapt" "$EXIT_DONE"
matches "an echoed call, no go: the omission is named" 'literals check is not in .check' "$out"
no_ "an echoed call, no go: no literals baseline" git -C "$P" cat-file -e "kit-setup:$LITERALS_BASELINE"

repo adapted; put go.mod 'module demo' '' "$GO_DIRECTIVE"; put main.go 'package main' '' "var port = $MAGIC" '' 'func main() {}'; commit
adapt_answers committed '.profile = "go-server"'
adapt
exits "adapted, no go: adapt" "$EXIT_DONE"
on_kit_branch "adapted, no go"
left_out "adapted, no go"
git -C "$P" checkout -q main
named_again "adapted, no go, run again"
git -C "$P" checkout -q kit-setup
follow "adapted, no go"
PATH="$go_root/bin:$PATH" adapt
exits "after the step: the run finishes" "$EXIT_DONE"
no_ "after the step: nothing is named as left out" grep -qE 'literals check is not in' <<<"$out"
PATH="$WITH_GO"
exit "$fails"
