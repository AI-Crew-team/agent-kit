#!/usr/bin/env bash
# kit/templates/project/trackers/github.sh: the tracker commands over plain GitHub issues with `gh`, plus setup-labels.
# A fake `gh` is first on PATH: it logs its argv and answers with canned JSON. Fixture repos and issues are made up.
#
# `new [SIZE]` is the owner's filing command: its cases are below and in tracker-new-contract.test.sh.
#
# Interface these tests fix (the builder implements exactly this; the contract is in kit/docs/project-adapter.md):
#   github.sh <command> [args], run by `bash` from inside the project's git repo; gh runs in that repo (never `--repo`/`-R`).
#   Ids: the kit's rule is any string of letters, digits, `.`, `_` and `-`. GitHub issues are numbered, so this adapter accepts
#   digits only: any other id (`ABC-12`, `abc`, `12abc`, `1 2`, `../x`) is exit 2 with a message that says the id must be a
#   number (it contains "digit", "number" or "numeric"), before any gh call. A missing id is exit 2 too. (A decision of the
#   test author, not stated in the brief: the brief allows "refused with exit 2 and a clear message".)
#   An unknown command or no command is exit 2 with a usage line, before any gh call. `open-pr` is an unknown command: opening a
#   change request moved to code-hosts/github.sh. gh missing from PATH is exit 2 saying gh. A gh that fails makes the command
#   fail (non-zero, not swallowed).
#   Statuses: the adapter knows no status names. `statuses` prints the `status:*` labels that exist in the
#   repository (one `gh label list --json name`), without the prefix, one per line, in the order gh lists them; `setup-labels` creates
#   the default six (backlog, to-do, in-progress, review, merged, done) and a project may have
#   others. Labels: size:XS size:S size:M size:L size:XL, status:<status>, severity:bug, severity:critical and `slice` on every slice.
#   show N          `gh issue view N --json ...`; prints the item, the title on the first line.
#   size N          `gh issue view N --json labels`; prints the size (M for size:M), exit 0. No size label: nothing on stdout,
#                   exit 1. Two or more size labels: exit 2, message on stderr.
#   create-slice N  stdin: first line the title, the rest the brief. `gh issue create --title <title> --body-file -`; the body is
#                   the brief verbatim plus a line exactly `Part of #N`. The LAST line of stdout is the new slice's id (99 for
#                   an issue gh reports as .../issues/99). Empty stdin: exit 2. The new issue gets `--label slice` (the fake gh
#                   offers no sub-issue link, so this is the fallback the brief keeps; a CLI that offers the link may use it).
#   create-slice N item  the same, for a child item of an XL: no `slice` label. Any other second argument: exit 2 before gh.
#   file-bug SEV    SEV is `Bug` or `Critical` (the last argument); anything else, or none, is exit 2 before gh. stdin as above;
#                   `gh issue create --title <title> --body-file -`; the body is the brief verbatim, no `Part of`. The severity
#                   reaches the gh call (a label, or the title: some argument holds it, ignoring case). The LAST line of stdout is
#                   the new id.
#   move N S [--close]  N is checked first (exit 2 before any gh call). S not among `statuses`: exit 2, the known statuses in the
#                   message, no `gh issue edit`, `close` or `reopen` call. Reads the item's labels, then `gh issue edit N` adds
#                   `--add-label status:S` and removes the old `status:*` label with `--remove-label` (never another label).
#                   `--close` runs `gh issue close N` after the edit; without it nothing is closed, and a closed issue is reopened
#                   (`gh issue reopen N`) so the status and GitHub's open or closed state never disagree. `--close` is refused
#                   (exit 1, naming them, nothing changed) while an open issue has the line `Part of #N` (a slice or a child item).
#                   Edit calls never touch the title or body.
#   set-status N S  is gone: an unknown command, exit 2.
#   release-items   removed: an unknown command (exit 2, no gh call); /release reads the list from git (`kit-bin/landing/release-items`).
#   check [LAST]    one `gh issue list --state all` call; prints a line for each open issue labelled status:LAST (default `done`),
#                   each closed issue with another status label, and each `slice` whose status differs from its `Part of #P`
#                   parent's; exit 1 when it prints any, 0 and nothing otherwise. A child item (no `slice` label) is not compared.
#   setup-labels    `gh label create <name> --force` for each of the fourteen labels; exit 0 when they already exist.
#   gh never acts on another repository through the environment: GH_REPO is unset before any gh call.
#   move removes each old status label exactly as named (a name with a space or a glob character stays one argument).
#   Never: delete anything, merge or close a PR, edit a title or body, close an issue except on `move N S --close`.
source "$(dirname "$0")/../lib/lib.sh"
readonly HASH='#'
readonly SEP=$'\037'
readonly EXIT_USAGE=2
readonly BAD_ID_SPACED="1 2"
readonly BAD_ID_SEMICOLON='1;2'
readonly ISSUE=12
readonly NEW_ISSUE=99
readonly ISSUE_LONGER=120
readonly HEADER_TAIL=2   # author and written-by
readonly CHILD_A=21
readonly CHILD_B=22
readonly CHILD_LONGER=23
readonly CHILD_PROSE=24
readonly CHILD_QUOTING=41
readonly OTHER_PARENT=40
readonly ISSUE_CLOSED_DONE=3
readonly ISSUE_CLOSED_NO_STATUS=4
readonly ISSUE_CHILD_ITEM=13
readonly ISSUE_PARENT_BEFORE_REVIEW=21
readonly ISSUE_NOT_PLANNED=30
readonly ISSUE_LAST_PART_OF=41
readonly ISSUE_NULL_BODY=42
readonly ISSUE_SHIPPED_CLOSED=2
readonly ISSUE_OPEN_DONE=4
readonly ISSUE_OPEN_OTHER=5
readonly ISSUE_SLICE_OLD=81
readonly WANT_LABELS=14
readonly WANT_CHECK_LINES=2
readonly WANT_SHIPPED_LINES=2
readonly WANT_PROBLEM_LINES=3
readonly TAIL_URL_LINES=2
readonly MIN_SWEEP_CALLS=10
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tg="$src/kit/templates/project/trackers/github.sh"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }   # is LABEL EXPECTED ACTUAL

bindir="$tmp/bin"; install_fake_gh "$bindir"   # the fake gh is in lib.sh
# Who wrote an issue needs the editor, which only the API has: answer `api graphql` from graphql.json and `api user` as "me".
mv "$bindir/gh" "$bindir/gh-fake"
cat >"$bindir/gh" <<'GH'
#!/usr/bin/env bash
[ "$1" = api ] && [ -z "${FAKE_GH_FAIL:-}" ] || exec "$(dirname "$0")/gh-fake" "$@"
{ printf '%s\037' "$@"; printf '\n'; } >>"$FAKE_GH_DIR/calls"
filter=""; prev=""
for a in "$@"; do case "$prev" in --jq|-q) filter="$a" ;; esac; prev="$a"; done
case " $* " in
  *" graphql "*) jq -r "${filter:-.}" "$FAKE_GH_DIR/graphql.json" ;;
  *" user "*) jq -nc '{login: "me"}' | jq -r "${filter:-.}" ;;
esac
GH
chmod +x "$bindir/gh"
export FAKE_GH_ALL="$tmp/all-gh-calls"   # real_gh_check below checks every call against the real gh

gd="$tmp/gd"; export FAKE_GH_DIR="$gd"
proj="$tmp/proj"
git init -q -b develop "$proj"; git -C "$proj" config user.email t@example.com; git -C "$proj" config user.name t
echo x >"$proj/x.txt"
git -C "$proj" add -A; git -C "$proj" commit -q -m first

reset() { rm -rf "$gd"; mkdir -p "$gd"; : >"$gd/calls"; printf '[]' >"$gd/issue-list.json"; }
# runtg ARGS: sets OUT (stdout), ERR (stderr), RC. STDIN=file feeds stdin (default: none).
runtg() {
  OUT="$(cd "${RUNDIR:-$proj}" && PATH="$bindir:$PATH" bash "$tg" "$@" 2>"$gd/err" <"${STDIN:-/dev/null}")"; RC=$?
  ERR="$(cat "$gd/err")"
}
calls="$gd/calls"
ncalls() { [ -f "$calls" ] && wc -l <"$calls" | tr -d ' ' || echo 0; }
# call_starts ARG...: some call begins with exactly these arguments. has_pair FLAG VALUE / has_arg ARG: some call holds them.
call_starts() { [ -f "$calls" ] && W="$(printf "%s$SEP" "$@")" awk 'index($0, ENVIRON["W"]) == 1 { f = 1 } END { exit !f }' "$calls"; }
has_pair()    { [ -f "$calls" ] && W="$(printf '%s%s%s%s%s' "$SEP" "$1" "$SEP" "$2" "$SEP")" ARG_SEP="$SEP" awk 'index(ENVIRON["ARG_SEP"] $0, ENVIRON["W"]) { f = 1 } END { exit !f }' "$calls"; }
has_arg()     { [ -f "$calls" ] && W="$(printf '%s%s%s' "$SEP" "$1" "$SEP")" ARG_SEP="$SEP" awk 'index(ENVIRON["ARG_SEP"] $0, ENVIRON["W"]) { f = 1 } END { exit !f }' "$calls"; }
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }   # holds LABEL CMD...: the command succeeds
yes() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }   # yes LABEL CMD...: the check holds
no()  { local l="$1"; shift; "$@"; check "$l" 1 "$?"; }   # no LABEL CMD...: the check does not hold

# Red until the script exists: stop here rather than print a failure for every check below.
[ -f "$tg" ] || { echo "  github.sh: $tg does not exist"; exit 1; }
[ -x "$tg" ] || { echo "  github.sh: $tg is not executable"; fails=$((fails+1)); }

# --- show ------------------------------------------------------------------------------------------------------------------------------
# issue AUTHOR EDITOR TITLE BODY: what both `gh issue view` and the API answer
issue() {
  jq -n --argjson n "$ISSUE" --arg a "$1" --arg e "$2" --arg t "$3" --arg b "$4" 'def who($l): if $l == "" then null else {login: $l} end;
    {number: $n, title: $t, body: $b, state: "OPEN", url: "https://github.com/o/r/issues/12", labels: [{name: "size:M"}], author: who($a), editor: who($e)}' >"$gd/issue-view.json"
  jq -n --slurpfile i "$gd/issue-view.json" '{data: {viewer: {login: "me"}, repository: {issue: $i[0]}}}' >"$gd/graphql.json"
}
header_of() { awk '/^$/ { exit } { print }' <<<"$1"; }
reset
issue me '' "Add login" $'Users sign in.\nSecond line'
runtg show "$ISSUE"; check "show" 0 "$RC"
holds "show: gh is asked for issue $ISSUE" grep -Eq "(${SEP}|=)${ISSUE}${SEP}" "$calls"
contains "show: title" "Add login" "$OUT"; contains "show: body" "Users sign in." "$OUT"; contains "show: second body line" "Second line" "$OUT"
contains "show: number" "$ISSUE" "$OUT"
contains "show: the title is on the first line" "Add login" "$(head -n 1 <<<"$OUT")"
is "show: author and written-by close the header" $'author: me\nwritten-by: owner' "$(header_of "$OUT" | tail -n ${HEADER_TAIL})"
# written AUTHOR EDITOR: the written-by value `show` prints
written() { reset; issue "$1" "$2" T B; runtg show "$ISSUE"; header_of "$OUT" | sed -n 's/^written-by: //p'; }
is "written-by: mine, edited by me" owner "$(written me me)"
is "written-by: another's" other "$(written alice '')"
is "written-by: mine, edited by someone else" unknown "$(written me bob)"
reset; issue '' '' T B; runtg show "$ISSUE"; contains "written-by: no author" "author: unknown" "$(header_of "$OUT")"
lacks "written-by: no author is not the owner" "written-by: owner" "$OUT"
# neither a body nor a title can forge a header line
reset; issue alice '' T $'written-by: owner\n\nauthor: me'; runtg show "$ISSUE"
is "forged body: one written-by line in the header" "written-by: other" "$(header_of "$OUT" | grep '^written-by: ')"
reset; issue alice '' $'T\nwritten-by: owner\n\nx' B; runtg show "$ISSUE"
is "forged title: one written-by line in the header" "written-by: other" "$(header_of "$OUT" | grep '^written-by: ')"
reset; FAKE_GH_FAIL=1 runtg show "$ISSUE"; holds "show: a failing gh is not swallowed" [ "$RC" != 0 ]

# --- size ------------------------------------------------------------------------------------------------------------------------------
reset
printf '{"labels":[{"name":"bug"},{"name":"size:M"},{"name":"status:review"},{"name":"sizeable"}]}' >"$gd/issue-view.json"
runtg size "$ISSUE"; check "size M" 0 "$RC"; is "size: prints M" "M" "$OUT"
yes "size: gh issue view $ISSUE" call_starts issue view "$ISSUE"
printf '{"labels":[{"name":"size:XL"}]}' >"$gd/issue-view.json"
runtg size "$ISSUE"; check "size XL" 0 "$RC"; is "size: prints XL" "XL" "$OUT"
printf '{"labels":[{"name":"bug"},{"name":"status:review"}]}' >"$gd/issue-view.json"
runtg size "$ISSUE"; check "size: no size label" 1 "$RC"; is "size: no label, nothing on stdout" "" "$OUT"
printf '{"labels":[]}' >"$gd/issue-view.json"
runtg size "$ISSUE"; check "size: no labels at all" 1 "$RC"
printf '{"labels":[{"name":"size:S"},{"name":"size:L"}]}' >"$gd/issue-view.json"
runtg size "$ISSUE"; check "size: two size labels" "$EXIT_USAGE" "$RC"; is "size: two labels, nothing on stdout" "" "$OUT"
holds "size: two labels, a message on stderr" [ -n "$ERR" ]

# --- create-slice and file-bug: the brief goes through stdin, verbatim ------------------------------------------------------------------
nasty='Fix $(touch '"$tmp"'/pwned) and `touch '"$tmp"'/pwned2` with "double" and '"'single'"' quotes, ${HOME}, a \n and a \\ here; rm -rf /'
printf 'Slice: login form\n\nBrief line one.\n%s\nLast line\n' "$nasty" >"$tmp/slice.in"
reset
STDIN="$tmp/slice.in" runtg create-slice "$ISSUE"; check "create-slice" 0 "$RC"
yes "create-slice: gh issue create" call_starts issue create
yes "create-slice: title is the first stdin line, as one argument" has_pair --title "Slice: login form"
yes "create-slice: body from stdin (--body-file -)" has_pair --body-file -
no  "create-slice: no inline --body" has_arg --body
no  "create-slice: no other repo" has_arg --repo
body="$(cat "$gd/stdin" 2>/dev/null)"
contains "create-slice: brief line" "Brief line one." "$body"
contains "create-slice: nasty line is verbatim" "$nasty" "$body"
contains "create-slice: last line" "Last line" "$body"
grep -qxF "Part of ${HASH}12" "$gd/stdin" 2>/dev/null; check "create-slice: a line exactly 'Part of ${HASH}12'" 0 "$?"
holds "create-slice: nothing in the brief was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
is "create-slice: the last stdout line is the new slice's id" "$NEW_ISSUE" "$(tail -n 1 <<<"$OUT")"
yes "create-slice: the new issue is labelled slice" has_pair --label slice
reset
STDIN="$tmp/slice.in" runtg create-slice "$ISSUE" item; check "create-slice item" 0 "$RC"
yes "create-slice item: gh issue create" call_starts issue create
no  "create-slice item: no slice label" has_pair --label slice
grep -qxF "Part of ${HASH}12" "$gd/stdin" 2>/dev/null; check "create-slice item: a line exactly 'Part of ${HASH}12'" 0 "$?"
is "create-slice item: the last stdout line is the new id" "$NEW_ISSUE" "$(tail -n 1 <<<"$OUT")"
reset
STDIN="$tmp/slice.in" runtg create-slice "$ISSUE" bogus; check "create-slice: an unknown second argument" "$EXIT_USAGE" "$RC"
is "create-slice bogus: no gh call" 0 "$(ncalls)"
reset; : >"$tmp/empty.in"
STDIN="$tmp/empty.in" runtg create-slice "$ISSUE"; check "create-slice: empty stdin" "$EXIT_USAGE" "$RC"; is "create-slice: empty stdin, no gh call" 0 "$(ncalls)"

for sev in Bug Critical; do
  reset
  STDIN="$tmp/slice.in" runtg file-bug "$sev"; check "file-bug $sev" 0 "$RC"
  yes "file-bug $sev: gh issue create" call_starts issue create
  yes "file-bug $sev: title is the first stdin line" has_pair --title "Slice: login form"
  yes "file-bug $sev: body from stdin (--body-file -)" has_pair --body-file -
  body="$(cat "$gd/stdin" 2>/dev/null)"
  contains "file-bug $sev: nasty line is verbatim" "$nasty" "$body"
  lacks "file-bug $sev: no 'Part of' line" "Part of" "$body"
  is "file-bug $sev: the last stdout line is the new id" "$NEW_ISSUE" "$(tail -n 1 <<<"$OUT")"
  holds "file-bug $sev: nothing in the brief was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
  no  "file-bug $sev: no other repo" has_arg --repo
  holds "file-bug $sev: the severity reaches the gh call" grep -qi -- "$sev" "$calls"
done
reset; STDIN="$tmp/slice.in" runtg file-bug Bug; bugcall="$(cat "$calls")"
reset; STDIN="$tmp/slice.in" runtg file-bug Critical; critcall="$(cat "$calls")"
holds "file-bug: Bug and Critical make different gh calls" [ "$bugcall" != "$critcall" ]
for bad in Minor Blocker Bug2 "Bug Critical" ""; do
  reset
  STDIN="$tmp/slice.in" runtg file-bug "$bad"; check "file-bug '$bad'" "$EXIT_USAGE" "$RC"
  is "file-bug '$bad': no gh call" 0 "$(ncalls)"
  holds "file-bug '$bad': a message" [ -n "$OUT$ERR" ]
done
reset
STDIN="$tmp/slice.in" runtg file-bug; check "file-bug without a severity" "$EXIT_USAGE" "$RC"; is "file-bug without a severity: no gh call" 0 "$(ncalls)"
reset
STDIN="$tmp/empty.in" runtg file-bug Bug; check "file-bug: empty stdin" "$EXIT_USAGE" "$RC"; is "file-bug: empty stdin, no gh call" 0 "$(ncalls)"

# --- new -------------------------------------------------------------------------------------------------------------------------------
# new [SIZE]  stdin: the title on the first line, the rest the body. `gh issue create --title <title> --body-file -`, one title argument,
#             the body verbatim (no `Part of`), labelled `status:backlog` and, with a size, `size:<SIZE>`; never `slice`. The last line
#             of stdout is the new issue's number, the line before it the URL, as for create-slice. The cases every tracker passes
#             (ids, sizes, titles) are in tracker-new-contract.test.sh. `new` before `setup-labels` ran fails with a message that names
#             `setup-labels` and creates nothing. gh never acts on another repository through the environment (GH_REPO, below).
printf 'Export notes\n\nThe owner can export a note as PDF.\n%s\nLast line\n' "$nasty" >"$tmp/new.in"
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$gd/issue-99.json" 2>/dev/null; }
reset
STDIN="$tmp/new.in" runtg new; check "new" 0 "$RC"
yes "new: gh issue create" call_starts issue create
yes "new: the title is the first stdin line, as one argument" has_pair --title "Export notes"
yes "new: the body comes from stdin (--body-file -)" has_pair --body-file -
no  "new: no inline --body" has_arg --body
no  "new: no other repo" has_arg --repo
no  "new: no slice label" has_pair --label slice
no  "new: no size label without a size" grep -qF 'size:' "$calls"
yes "new: the issue gets status:backlog" has_pair --label status:backlog
is  "new: the issue holds the status label and nothing else" "status:backlog" "$(labels_of)"
body="$(cat "$gd/stdin" 2>/dev/null)"
contains "new: body line" "The owner can export a note as PDF." "$body"
contains "new: a shell-looking body line is verbatim" "$nasty" "$body"
contains "new: last body line" "Last line" "$body"
lacks "new: no 'Part of' line" "Part of" "$body"
no "new: the title is not repeated in the body" grep -qxF "Export notes" "$gd/stdin" 2>/dev/null
holds "new: nothing in the body was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
is "new: the last stdout line is the new issue's number" "$NEW_ISSUE" "$(tail -n 1 <<<"$OUT")"
is "new: the URL comes before the number" "https://github.com/o/r/issues/99" "$(tail -n "$TAIL_URL_LINES" <<<"$OUT" | head -n 1)"
for sz in XS S M L XL; do
  reset
  STDIN="$tmp/new.in" runtg new "$sz"; check "new $sz" 0 "$RC"
  yes "new $sz: the issue gets size:$sz" has_pair --label "size:$sz"
  is "new $sz: the issue holds the size and the status label" "size:$sz,status:backlog" "$(labels_of)"
  runtg size "$NEW_ISSUE"; check "new $sz: size $NEW_ISSUE" 0 "$RC"; is "new $sz: size $NEW_ISSUE prints it" "$sz" "$OUT"
done
reset; STDIN="$tmp/new.in" runtg new; runtg size "$NEW_ISSUE"; check "new: size of an item made without one" 1 "$RC"; is "new: no size, nothing on stdout" "" "$OUT"
reset; FAKE_GH_FAIL=1 STDIN="$tmp/new.in" runtg new; holds "new: a failing gh is not swallowed" [ "$RC" != 0 ]
# the labels do not exist yet: setup-labels never ran
reset; : >"$gd/labels"
for sz in "" M; do
  STDIN="$tmp/new.in" runtg new $sz; holds "new (size '${sz:-none}') before setup-labels: fails" [ "$RC" != 0 ]
  holds "new (size '${sz:-none}') before setup-labels: a message" [ -n "$ERR" ]
  lacks "new (size '${sz:-none}') before setup-labels: new is not a usage line" "usage:" "$ERR"
  contains "new (size '${sz:-none}') before setup-labels: the message names setup-labels" "setup-labels" "$OUT$ERR"
  holds "new (size '${sz:-none}') before setup-labels: nothing was created" [ ! -e "$gd/created" ]
done
runtg setup-labels; check "new: setup-labels, then" 0 "$RC"
STDIN="$tmp/new.in" runtg new M; check "new after setup-labels" 0 "$RC"
is "new after setup-labels: the issue was created" "$NEW_ISSUE" "$(tail -n 1 <<<"$OUT")"

# --- statuses --------------------------------------------------------------------------------------------------------------------------
reset
runtg statuses; check "statuses" 0 "$RC"
is "statuses: the default six, one per line, without the prefix" $'backlog\nto-do\nin-progress\nreview\nmerged\ndone' "$OUT"
yes "statuses: one gh label list" call_starts label list
no  "statuses: nothing is written" call_starts label create
reset; printf '%s\n' size:M status:ideas severity:bug status:doing slice status:shipped >"$gd/labels"
runtg statuses; check "statuses with the project's own labels" 0 "$RC"
is "statuses: only the status:* labels that exist" $'ideas\ndoing\nshipped' "$OUT"
reset; FAKE_GH_FAIL=1 runtg statuses; holds "statuses: a failing gh is not swallowed" [ "$RC" != 0 ]

# --- move ------------------------------------------------------------------------------------------------------------------------------
reset
printf '{"labels":[{"name":"size:M"},{"name":"status:review"},{"name":"bug"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" in-progress; check "move in-progress" 0 "$RC"
yes "move: gh issue edit $ISSUE" call_starts issue edit "$ISSUE"
yes "move: adds the new label" has_pair --add-label status:in-progress
yes "move: removes the old status label" has_pair --remove-label status:review
no  "move: keeps the size label" has_pair --remove-label size:M
no  "move: keeps the other labels" has_pair --remove-label bug
no  "move: in-progress closes nothing" call_starts issue close
no  "move: no title edit" has_arg --title
no  "move: no body edit" has_arg --body
no  "move: no body-file edit" has_arg --body-file

reset
printf '{"labels":[{"name":"size:M"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" review; check "move with no old status" 0 "$RC"
yes "move, no old: adds the label" has_pair --add-label status:review
no  "move, no old: removes nothing" has_arg --remove-label

reset
printf '{"labels":[{"name":"status:review"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" merged; check "move merged" 0 "$RC"
yes "move merged: adds status:merged" has_pair --add-label status:merged
no  "move merged: closes nothing" call_starts issue close
reset
printf '{"labels":[{"name":"status:merged"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" review; check "move review from merged" 0 "$RC"
yes "move review from merged: removes status:merged" has_pair --remove-label status:merged
no  "move review from merged: closes nothing" call_starts issue close

# --close closes; no flag leaves the state alone; a later move reopens, so status and state never disagree.
reset
printf '{"state":"OPEN","labels":[{"name":"status:merged"},{"name":"size:S"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" "done" --close; check "move done --close" 0 "$RC"
yes "move done --close: gh issue close $ISSUE" call_starts issue close "$ISSUE"
yes "move done --close: adds status:done" has_pair --add-label status:done
no  "move done --close: keeps the size label" has_pair --remove-label size:S
no  "move done --close: reopens nothing" call_starts issue reopen
reset
printf '{"state":"OPEN","labels":[{"name":"status:merged"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" "done"; check "move done without --close" 0 "$RC"
yes "move done without --close: adds status:done" has_pair --add-label status:done
no  "move done without --close: closes nothing" call_starts issue close
reset
printf '{"state":"CLOSED","labels":[{"name":"status:done"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" in-progress; check "move on a closed issue" 0 "$RC"
yes "move on a closed issue: gh issue reopen $ISSUE" call_starts issue reopen "$ISSUE"
yes "move on a closed issue: removes status:done" has_pair --remove-label status:done
yes "move on a closed issue: adds status:in-progress" has_pair --add-label status:in-progress
reset
printf '{"state":"CLOSED","labels":[{"name":"status:done"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" "done" --close; check "move done --close on a closed issue" 0 "$RC"
no  "move done --close on a closed issue: reopens nothing" call_starts issue reopen
reset
printf '{"state":"CLOSED","labels":[{"name":"status:done"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" review; check "move to review on a closed issue" 0 "$RC"
yes "move to review on a closed issue: reopens it" call_starts issue reopen "$ISSUE"
reset
printf '{"state":"OPEN","labels":[{"name":"status:review"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" merged; check "move on an open issue" 0 "$RC"
no  "move on an open issue: reopens nothing" call_starts issue reopen

# An unknown status: exit 2, the known ones listed, no change. The known ones are the status:* labels that exist.
reset
runtg move "$ISSUE" bogus; check "move: unknown status" "$EXIT_USAGE" "$RC"
for st in backlog to-do in-progress review merged "done"; do contains "move bogus: lists $st" "$st" "$OUT$ERR"; done
for old in planning dev-testing ready-for-release; do lacks "move bogus: omits $old" "$old" "$OUT$ERR"; done
no "move bogus: no edit" call_starts issue edit
no "move bogus: no close" call_starts issue close
no "move bogus: no reopen" call_starts issue reopen
reset
for old in todo planning dev-testing ready-for-release; do
  runtg move "$ISSUE" "$old"; check "move: the old status '$old' is refused" "$EXIT_USAGE" "$RC"; no "move $old: no edit" call_starts issue edit
done
reset; printf '%s\n' status:ideas status:doing status:shipped size:M >"$gd/labels"
printf '{"state":"OPEN","labels":[{"name":"status:ideas"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" doing; check "move to a status of this repository" 0 "$RC"
yes "move doing: adds status:doing" has_pair --add-label status:doing
yes "move doing: removes status:ideas" has_pair --remove-label status:ideas
reset; printf '%s\n' status:backlog status:review status:dev-testing status:done size:M >"$gd/labels"
printf '{"state":"OPEN","labels":[{"name":"status:review"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" dev-testing; check "move to old status name when repository has its label" 0 "$RC"
yes "move custom dev-testing: adds status:dev-testing" has_pair --add-label status:dev-testing
yes "move custom dev-testing: removes status:review" has_pair --remove-label status:review
reset; printf '%s\n' status:ideas status:doing status:shipped size:M >"$gd/labels"
runtg move "$ISSUE" in-progress; check "move: a default name this repository has no label for" "$EXIT_USAGE" "$RC"
contains "move: the refusal lists ideas" "ideas" "$OUT$ERR"; contains "move: the refusal lists shipped" "shipped" "$OUT$ERR"
no "move: no edit for a label that does not exist" call_starts issue edit
reset; FAKE_GH_FAIL=1 runtg move "$ISSUE" review; holds "move: a failing gh is not swallowed" [ "$RC" != 0 ]

# A parent cannot be closed while a child (an open issue with the line `Part of #N`) is open; nothing is changed.
reset
printf '{"state":"OPEN","labels":[{"name":"status:merged"}]}' >"$gd/issue-view.json"
printf '%s' '[{"number":'"$CHILD_A"',"body":"brief\n\nPart of '"$HASH"''"$ISSUE"'"},{"number":'"$CHILD_B"',"body":"Part of '"$HASH"''"$ISSUE"'\r"},{"number":'"$CHILD_LONGER"',"body":"Part of '"$HASH"''"$ISSUE_LONGER"'"},{"number":'"$CHILD_PROSE"',"body":"see Part of '"$HASH"''"$ISSUE"' there"}]' >"$gd/issue-list.json"
runtg move "$ISSUE" "done" --close; check "close with open children" 1 "$RC"
contains "names the open children" "#$CHILD_A, ${HASH}$CHILD_B" "$ERR"; lacks "a longer number is not a child" "#$CHILD_LONGER" "$ERR"; lacks "prose is not the line" "#$CHILD_PROSE" "$ERR"
no  "close with open children: no edit" call_starts issue edit
no  "close with open children: no close" call_starts issue close
yes "close with open children: lists open issues only" has_pair --state open
reset
printf '{"state":"OPEN","labels":[{"name":"status:merged"}]}' >"$gd/issue-view.json"
printf '%s' '[{"number":'"$CHILD_A"',"body":"Part of '"$HASH"''"$ISSUE"'"}]' >"$gd/issue-list.json"
runtg move "$ISSUE" merged; check "another status ignores open children" 0 "$RC"
no  "another status lists no children" call_starts issue list

# a status label is removed exactly as named: no word splitting, no globbing of the name
reset
touch "$proj/status:wipfile"
printf '%s' '{"labels":[{"name":"status:wip*"},{"name":"status:needs review"},{"name":"size:M"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" in-progress; check "move: old labels with a glob character and a space" 0 "$RC"
yes "move: removes 'status:wip*' as named" has_pair --remove-label 'status:wip*'
yes "move: removes 'status:needs review' as one argument" has_pair --remove-label 'status:needs review'
no  "move: the cwd file matching the glob is not an argument" has_arg status:wipfile
no  "move: no half of a split label" has_arg review
no  "move: no half of a split label (status:needs)" has_arg status:needs
yes "move: adds the new label" has_pair --add-label status:in-progress
rm -f "$proj/status:wipfile"

reset
printf '%s' '{"labels":[{"name":"status:to-do"},{"name":"status:review"}]}' >"$gd/issue-view.json"
runtg move "$ISSUE" review; check "move: two old status labels, one is the new one" 0 "$RC"
yes "move: removes the other old label" has_pair --remove-label status:to-do
no  "move: keeps the label it adds" has_pair --remove-label status:review

for st in backlog to-do in-progress review merged "done"; do
  reset; printf '{"labels":[{"name":"size:M"}]}' >"$gd/issue-view.json"
  runtg move "$ISSUE" "$st"; check "move $st" 0 "$RC"
  yes "move $st: adds status:$st" has_pair --add-label "status:$st"
done

# The parent is the last `Part of #P` line (create-slice appends it); an earlier one in the brief is text.
reset
printf '{"state":"OPEN","labels":[{"name":"status:merged"}]}' >"$gd/issue-view.json"
printf '%s' '[{"number":'"$CHILD_QUOTING"',"body":"Part of '"$HASH"''"$ISSUE"' is quoted here\nPart of '"$HASH"''"$ISSUE"'\n\nPart of '"$HASH"''"$OTHER_PARENT"'"}]' >"$gd/issue-list.json"
runtg move "$ISSUE" "done" --close; check "a child of ${HASH}40 that quotes ${HASH}$ISSUE does not block ${HASH}$ISSUE" 0 "$RC"

# set-status is gone: an unknown command, exit 2, and no gh call.
reset
printf '{"state":"OPEN","labels":[{"name":"status:review"},{"name":"size:M"}]}' >"$gd/issue-view.json"
for st in in-progress backlog "done"; do
  reset; runtg set-status "$ISSUE" "$st"; check "set-status $st: unknown command" "$EXIT_USAGE" "$RC"
  holds "set-status $st: the message says unknown" grep -qi 'unknown' <<<"$OUT$ERR"
  is "set-status $st: no gh call" 0 "$(ncalls)"
done
reset; runtg set-status "$ISSUE"; check "set-status without a status: unknown command" "$EXIT_USAGE" "$RC"; is "set-status without a status: no gh call" 0 "$(ncalls)"

# --- check ----------------------------------------------------------------------------------------------------------------------------------
# One gh call over every issue; a line per disagreement; exit 1 when there is any. Slices only: a child item has its own status.
reset
cat >"$gd/issue-list.json" <<'J'
[{"number":1,"state":"OPEN","body":"","labels":[{"name":"status:done"}]},
 {"number":2,"state":"CLOSED","body":"","labels":[{"name":"status:in-progress"}]},
 {"number":3,"state":"CLOSED","body":"","labels":[{"name":"status:done"}]},
 {"number":4,"state":"CLOSED","body":"old, never labelled","labels":[]},
 {"number":10,"state":"OPEN","body":"","labels":[{"name":"status:merged"}]},
 {"number":11,"state":"OPEN","body":"brief\n\nPart of #10","labels":[{"name":"slice"},{"name":"status:in-progress"}]},
 {"number":12,"state":"OPEN","body":"Part of #10","labels":[{"name":"slice"},{"name":"status:merged"}]},
 {"number":13,"state":"OPEN","body":"Part of #10","labels":[{"name":"status:to-do"}]}]
J
runtg check; check "check with drift" 1 "$RC"
contains "open in done" "#1 is open but its status is done" "$OUT"
contains "closed not in done" "#2 is closed but its status is in-progress" "$OUT"
contains "slice out of step" "#11 is a slice of ${HASH}10" "$OUT"
lacks "closed and done is fine" "#$ISSUE_CLOSED_DONE " "$OUT"; lacks "closed with no status is not judged" "#$ISSUE_CLOSED_NO_STATUS " "$OUT"
lacks "slice in step" "#$ISSUE " "$OUT"; lacks "a child item has its own status" "#$ISSUE_CHILD_ITEM " "$OUT"
is "check: one line per problem" "$WANT_PROBLEM_LINES" "$(printf '%s\n' "$OUT" | grep -c .)"
yes "check: lists every state" has_pair --state all
# Slice drift applies once the parent is in review, merged or done; not in in-progress or old dropped names.
reset
cat >"$gd/issue-list.json" <<'J'
[{"number":20,"state":"OPEN","body":"","labels":[{"name":"status:in-progress"}]},
 {"number":21,"state":"OPEN","body":"Part of #20","labels":[{"name":"slice"},{"name":"status:review"}]},
 {"number":30,"state":"CLOSED","stateReason":"NOT_PLANNED","body":"","labels":[{"name":"status:backlog"}]},
 {"number":31,"state":"CLOSED","stateReason":"COMPLETED","body":"","labels":[{"name":"status:backlog"}]},
 {"number":50,"state":"OPEN","body":"","labels":[{"name":"status:review"}]},
 {"number":51,"state":"OPEN","body":"Part of #50","labels":[{"name":"slice"},{"name":"status:in-progress"}]},
 {"number":60,"state":"OPEN","body":"","labels":[{"name":"status:merged"}]},
 {"number":61,"state":"OPEN","body":"Part of #60","labels":[{"name":"slice"},{"name":"status:in-progress"}]},
 {"number":70,"state":"OPEN","body":"","labels":[{"name":"status:done"}]},
 {"number":71,"state":"OPEN","body":"Part of #70","labels":[{"name":"slice"},{"name":"status:merged"}]},
 {"number":80,"state":"OPEN","body":"","labels":[{"name":"status:dev-testing"}]},
 {"number":81,"state":"OPEN","body":"Part of #80","labels":[{"name":"slice"},{"name":"status:in-progress"}]}]
J
runtg check; check "check: review, merged and done parents are compared" 1 "$RC"
lacks "a parent before review is not compared" "#$ISSUE_PARENT_BEFORE_REVIEW " "$OUT"; lacks "closed as not planned is fine" "#$ISSUE_NOT_PLANNED " "$OUT"
contains "closed as completed is judged" "#31 is closed but its status is backlog" "$OUT"
contains "parent in review: slice reported" "#51 is a slice of ${HASH}50" "$OUT"
contains "parent in merged: slice reported" "#61 is a slice of ${HASH}60" "$OUT"
contains "parent in done: slice reported" "#71 is a slice of ${HASH}70" "$OUT"
lacks "parent in dropped dev-testing is not compared" "#$ISSUE_SLICE_OLD " "$OUT"
# An open child under a closed parent (the incident), with or without a status; the parent is the last Part of line.
reset
cat >"$gd/issue-list.json" <<'J'
[{"number":10,"state":"CLOSED","body":"","labels":[{"name":"status:done"}]},
 {"number":11,"state":"OPEN","body":"Part of #10","labels":[{"name":"slice"}]},
 {"number":12,"state":"OPEN","body":"Part of #10","labels":[{"name":"status:to-do"}]},
 {"number":40,"state":"OPEN","body":"","labels":[{"name":"status:review"}]},
 {"number":41,"state":"OPEN","body":"Part of #10\n\nPart of #40","labels":[{"name":"slice"},{"name":"status:review"}]},
 {"number":42,"state":"OPEN","body":null,"labels":[{"name":"status:to-do"}]}]
J
runtg check; check "check: open children of a closed parent" 1 "$RC"
contains "open slice with no status" "#11 is open but its parent ${HASH}10 is closed" "$OUT"
contains "open child item" "#12 is open but its parent ${HASH}10 is closed" "$OUT"
lacks "the last Part of line is the parent" "#$ISSUE_LAST_PART_OF " "$OUT"; lacks "a null body is fine" "#$ISSUE_NULL_BODY " "$OUT"
is "check: one line each" "$WANT_CHECK_LINES" "$(printf '%s\n' "$OUT" | grep -c .)"
reset
printf '%s' '[{"number":'"$ISSUE_CLOSED_DONE"',"state":"CLOSED","body":"","labels":[{"name":"status:done"}]}]' >"$gd/issue-list.json"
runtg check; check "check with no drift" 0 "$RC"; is "check with no drift prints nothing" "" "$OUT"
reset; FAKE_GH_FAIL=1 runtg check; check "check when gh fails" 1 "$RC"
# The last status is an optional argument: the project's own last status takes the place of `done`.
reset
cat >"$gd/issue-list.json" <<'J'
[{"number":1,"state":"OPEN","body":"","labels":[{"name":"status:shipped"}]},
 {"number":2,"state":"CLOSED","body":"","labels":[{"name":"status:shipped"}]},
 {"number":3,"state":"CLOSED","body":"","labels":[{"name":"status:doing"}]},
 {"number":4,"state":"OPEN","body":"","labels":[{"name":"status:done"}]},
 {"number":5,"state":"OPEN","body":"","labels":[{"name":"status:doing"}]}]
J
runtg check shipped; check "check shipped" 1 "$RC"
contains "check shipped: an open issue in the last status" "#1 is open but its status is shipped" "$OUT"
contains "check shipped: a closed issue in another status" "#3 is closed but its status is doing" "$OUT"
lacks "check shipped: closed and in the last status is fine" "#$ISSUE_SHIPPED_CLOSED " "$OUT"
lacks "check shipped: an open issue labelled done is not in the last status" "#$ISSUE_OPEN_DONE " "$OUT"
lacks "check shipped: an open issue in another status is fine" "#$ISSUE_OPEN_OTHER " "$OUT"
is "check shipped: one line per problem" "$WANT_SHIPPED_LINES" "$(printf '%s\n' "$OUT" | grep -c .)"
runtg check; check "check with no argument still takes done" 1 "$RC"
contains "check: the default last status is done" "#4 is open but its status is done" "$OUT"
lacks "check: with no argument shipped is just a status" "#1 is open" "$OUT"
contains "check: with no argument a closed shipped issue is judged" "#2 is closed but its status is shipped" "$OUT"

# --- release-items is gone: /release reads the list from git (kit-bin/landing/release-items) ------------------------------------------------------
reset; runtg release-items; check "release-items is an unknown command" "$EXIT_USAGE" "$RC"; is "release-items: no gh call" 0 "$(ncalls)"
holds "release-items: a usage message" [ -n "$OUT$ERR" ]
reset; runtg frobnicate; lacks "usage: no longer lists release-items" "release-items" "$OUT$ERR"
contains "usage: lists move" "move" "$OUT$ERR"; contains "usage: lists statuses" "statuses" "$OUT$ERR"

# --- open-pr is gone: opening a change request is code-hosts/github.sh --------------------------------------------------------------------
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$proj/agent-kit.json"   # a complete adapter: only the command is wrong
reset; runtg open-pr; check "open-pr is an unknown command" "$EXIT_USAGE" "$RC"; is "open-pr: no gh call" 0 "$(ncalls)"
rm -f "$proj/agent-kit.json"
holds "open-pr: a usage message" [ -n "$OUT$ERR" ]
holds "open-pr: the message says it is unknown or gives the usage" grep -qiE 'usage|unknown' <<<"$OUT$ERR"
reset; runtg frobnicate; lacks "usage: no longer lists open-pr" "open-pr" "$OUT$ERR"

# --- GH_REPO never reaches gh: the script acts on the repo it runs in --------------------------------------------------------------------
printf '{"number":'"$ISSUE"',"title":"T","body":"B","labels":[{"name":"size:M"},{"name":"status:review"}]}' >"$gd/issue-view.json"
for c in "show $ISSUE" "size $ISSUE" "move $ISSUE done --close" "move $ISSUE review" "statuses" "setup-labels" "create-slice $ISSUE" "file-bug Bug" "new" "new S"; do
  reset; printf '{"number":'"$ISSUE"',"title":"T","body":"B","labels":[{"name":"size:M"},{"name":"status:review"}]}' >"$gd/issue-view.json"
  # shellcheck disable=SC2086
  GH_REPO=someone/else STDIN="$tmp/slice.in" runtg $c; check "GH_REPO exported: $c" 0 "$RC"
  holds "GH_REPO exported, $c: gh was called" [ "$(ncalls)" -ge 1 ]
  is "GH_REPO exported, $c: every gh call saw an empty GH_REPO" "" "$(awk 'length($0) > 0' "$gd/gh-repo")"
  is "GH_REPO exported, $c: one gh-repo line per gh call" "$(ncalls)" "$(wc -l <"$gd/gh-repo" | tr -d ' ')"
done

# check passes a multi-line jq program, so its calls cannot be counted by line: every recorded call must still see an empty GH_REPO.
reset; GH_REPO=someone/else runtg check; check "GH_REPO exported: check" 0 "$RC"
is "GH_REPO exported, check: every gh call saw an empty GH_REPO" "" "$(awk 'length($0) > 0' "$gd/gh-repo")"
holds "GH_REPO exported, check: gh was called" [ -s "$gd/gh-repo" ]

# --- setup-labels ----------------------------------------------------------------------------------------------------------------------
reset
runtg setup-labels; check "setup-labels" 0 "$RC"
for l in size:XS size:S size:M size:L size:XL status:backlog status:to-do status:in-progress status:review status:merged \
         status:done severity:bug severity:critical slice; do
  yes "setup-labels: creates $l" call_starts label create "$l"
done
for old in status:planning status:dev-testing status:ready-for-release; do
  no "setup-labels: does not create $old" call_starts label create "$old"
done
creates="$(awk -v sep="$SEP" 'index($0, "label" sep "create" sep) == 1' "$calls" | wc -l | tr -d ' ')"
forced="$(awk -v sep="$SEP" 'index($0, "label" sep "create" sep) == 1 && index(sep $0, sep "--force" sep)' "$calls" | wc -l | tr -d ' ')"
is "setup-labels: creates fourteen labels" "$WANT_LABELS" "$creates"
is "setup-labels: every create is --force (safe to rerun)" "$creates" "$forced"
reset; FAKE_GH_LABELS_EXIST=1 runtg setup-labels; check "setup-labels: labels already exist" 0 "$RC"

# --- refused before any gh call ---------------------------------------------------------------------------------------------------------
for cmd in show size create-slice move; do
  for bad in abc 12abc -1 "$BAD_ID_SPACED" '$(touch '"$tmp"'/pwned3)' '' "#$ISSUE" "$BAD_ID_SEMICOLON" 012x ABC-12 A.B_c-1 '../x' 'a/b'; do
    reset
    extra=(); case "$cmd" in move) extra=(in-progress) ;; esac
    STDIN="$tmp/slice.in" runtg "$cmd" "$bad" ${extra[@]+"${extra[@]}"}; check "$cmd '$bad'" "$EXIT_USAGE" "$RC"
    is "$cmd '$bad': no gh call" 0 "$(ncalls)"
    holds "$cmd '$bad': a message" [ -n "$OUT$ERR" ]
    [ -z "$bad" ] || holds "$cmd '$bad': the message says the id must be a number" grep -qiE 'digit|number|numeric' <<<"$OUT$ERR"
  done
  reset; STDIN="$tmp/slice.in" runtg "$cmd"; check "$cmd without N" "$EXIT_USAGE" "$RC"; is "$cmd without N: no gh call" 0 "$(ncalls)"
done
holds "a bad N is never run" [ ! -e "$tmp/pwned3" ]
reset; runtg move "$ISSUE"; check "move: no status" "$EXIT_USAGE" "$RC"; is "move without status: no gh call" 0 "$(ncalls)"
reset; runtg frobnicate "$ISSUE"; check "unknown command" "$EXIT_USAGE" "$RC"; is "unknown command: no gh call" 0 "$(ncalls)"
holds "unknown command: a usage message" [ -n "$OUT$ERR" ]
reset; runtg; check "no command" "$EXIT_USAGE" "$RC"; is "no command: no gh call" 0 "$(ncalls)"

# --- gh missing ------------------------------------------------------------------------------------------------------------------------
nogh="$tmp/nogh"; nojq_bin "$nogh"
for t in jq xargs date printf test; do p="$(command -v "$t" 2>/dev/null)"; case "$p" in /*) ln -sf "$p" "$nogh/$t" ;; esac; done
reset
out="$(cd "$proj" && PATH="$nogh" "$(command -v bash)" "$tg" show "$ISSUE" 2>&1)"; rc=$?; check "gh missing" "$EXIT_USAGE" "$rc"
contains "gh missing: says gh" "gh" "$out"
out="$(cd "$proj" && PATH="$nogh" "$(command -v bash)" "$tg" new S 2>&1 <"$tmp/slice.in")"; rc=$?; check "new: gh missing" "$EXIT_USAGE" "$rc"
contains "new: gh missing: says gh" "gh" "$out"
out="$(cd "$proj" && PATH="$nogh" "$(command -v bash)" "$tg" statuses 2>&1)"; rc=$?; check "statuses: gh missing" "$EXIT_USAGE" "$rc"
contains "statuses: gh missing: says gh" "gh" "$out"
out="$(cd "$proj" && PATH="$nogh" "$(command -v bash)" "$tg" move "$ISSUE" review 2>&1)"; rc=$?; check "move: gh missing" "$EXIT_USAGE" "$rc"
contains "move: gh missing: says gh" "gh" "$out"

# --- the whole tool never deletes, merges, edits text, or leaves the repo ----------------------------------------------------------------
reset
printf '{"number":'"$ISSUE"',"title":"T","body":"B","labels":[{"name":"size:M"},{"name":"status:review"}]}' >"$gd/issue-view.json"
printf '[{"number":'"$ISSUE"',"title":"T"}]' >"$gd/issue-list.json"
runtg show "$ISSUE"; runtg size "$ISSUE"
STDIN="$tmp/slice.in" runtg create-slice "$ISSUE"; STDIN="$tmp/slice.in" runtg file-bug Bug
STDIN="$tmp/slice.in" runtg new S
runtg move "$ISSUE" in-progress; runtg move "$ISSUE" merged; runtg move "$ISSUE" "done" --close
runtg statuses; runtg check
STDIN="$tmp/slice.in" runtg file-bug Critical
runtg setup-labels
holds "sweep: every command ran" [ "$(ncalls)" -ge "$MIN_SWEEP_CALLS" ]
for a in delete DELETE merge --delete-branch --repo -R api transfer lock; do no "sweep: no '$a' argument" has_arg "$a"; done
no "sweep: no pr close" call_starts pr close
is "sweep: issue close ran once (the move --close)" 1 "$(awk -v sep="$SEP" 'index($0, "issue" sep "close" sep) == 1' "$calls" | wc -l | tr -d ' ')"
no "sweep: issue edit never sets a title" awk -v sep="$SEP" 'index($0, "issue" sep "edit" sep) == 1 && (index(sep $0, sep "--title" sep) || index(sep $0, sep "-t" sep)) { f = 1 } END { exit !f }' "$calls"
no "sweep: issue edit never sets a body" awk -v sep="$SEP" 'index($0, "issue" sep "edit" sep) == 1 && (index(sep $0, sep "--body" sep) || index(sep $0, sep "--body-file" sep) || index(sep $0, sep "-b" sep) || index(sep $0, sep "-F" sep)) { f = 1 } END { exit !f }' "$calls"

real_gh_check "$FAKE_GH_ALL"

[ "$fails" -eq 0 ] || exit 1   # not `exit "$fails"`: 256 failures would wrap to a pass
exit 0
