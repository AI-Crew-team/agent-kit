#!/usr/bin/env bash
# bin/release-gate and GitHub's Mac computers: a suite that no list names, and every hook's tests, must have passed there on the
# tag's commit, or the push is refused. Only the suites of bin/laptop-suites.tsv and tests/linux-* run here. Doctor then leaves
# the hooks' tests out. Fixture repo, stub runner, stub doctor and stub github-passes.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW AGENT_KIT_RELEASE_ALL_HERE AGENT_KIT_RELEASE_WAIT
export RAN="$tmp/ran" ASKED="$tmp/asked" SAYS="$tmp/says" DOCTOR_ARGS="$tmp/doctor" BAD_SUITE="" BAD_SYSTEM="" DOCTOR_RC=0
readonly NO_COMMIT=0000000000000000000000000000000000000000
readonly OWN=tests/own.test.sh DOC=tests/doc.test.sh DESK=tests/desk.test.sh PACKAGE=tests/linux-package.test.sh LIVE=tests/live/net.test.sh
readonly GUARD=kit/hooks/guard/test.sh NOTE=kit/hooks/note/test.sh
readonly LINK=https://github.com/o/r/actions/runs/ LIST_FIELDS=2
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/tests/live" "$repo/tests/macos" "$repo/kit/bin/checks" "$repo/kit/hooks/guard" "$repo/kit/hooks/note" "$SAYS"
cp "$src/bin/release-gate" "$repo/bin/"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
cat >"$repo/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
readonly RESULT_PROTOCOL=2
echo "$*" >>"$RAN"
bad=0
for t in "$@"; do if [ "$t" = "$BAD_SUITE" ]; then echo "FAIL $t 1s"; bad=1; else echo "pass $t 1s"; fi; done
exit "$bad"
STUB
cat >"$repo/bin/github-passes" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$ASKED"
cat "$SAYS/$1"
[ "$1" != "$BAD_SYSTEM" ]
STUB
cat >"$repo/kit/bin/doctor" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$DOCTOR_ARGS"
[ "${1:-}" = --staged ] || printf '  ok   hook %s: tests pass\n' guard note
exit "$DOCTOR_RC"
STUB
chmod +x "$repo/tests/run.sh" "$repo/bin/github-passes" "$repo/kit/bin/doctor"
for t in "$OWN" "$DOC" "$DESK" "$PACKAGE" "$LIVE" "$GUARD" "$NOTE" tests/macos/suites.sh; do echo "# $t" >"$repo/$t"; done
printf '%s\ttext\n' "$DOC" >"$repo/bin/linux-suites.tsv"
printf '# a comment\n%s\tneeds a desk\n' "$DESK" >"$repo/bin/laptop-suites.tsv"
printf '# hook\tpath\nguard\ta\nnote\tb\n' >"$repo/bin/hook-inputs.tsv"
g add -A; g commit -qm base
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# push [NAME=VALUE...]: HEAD as a tag, on a repository that proved nothing yet; sets out, rc, ran, doctor and record
push() { rm -f "$repo/.git/agent-kit/ledger.tsv"; push_again "$@"; }
push_again() {
  rm -f "$repo/.git/agent-kit/releases/"*
  : >"$RAN"; : >"$ASKED"; : >"$DOCTOR_ARGS"; g tag -f now >/dev/null
  out="$(cd "$repo" && printf 'refs/tags/now %s refs/tags/now %s\n' "$(g rev-parse HEAD)" "$NO_COMMIT" | env "$@" bin/release-gate 2>&1)"; rc=$?
  ran="$(cat "$RAN")"; doctor="$(cut -d ' ' -f 1 "$DOCTOR_ARGS")"; record="$(cat "$repo/.git/agent-kit/releases/"now-*.tsv 2>/dev/null)"
}
# passes SYSTEM SUITE...: what GitHub's SYSTEM says
passes() { local system="$1" t; shift; for t in "$@"; do printf '%s\t%s%s\n' "$t" "$LINK" "$system"; done >"$SAYS/$system"; }
green() { passes linux "$DOC"; passes macos "$OWN" "$LIVE" "$GUARD" "$NOTE"; }
place_of() { awk -F '\t' -v suite="$1" '$1 == suite { print $2 "|" $3 }' <<<"$record"; }
# refused LABEL SUITE: the push is refused, SUITE is named, and there is no record
refused() {
  is "$1: refused" 1 "$rc"; contains "$1: the suite is named" "  $2" "$out"; contains "$1: why" "no pass on GitHub's Mac computers" "$out"
  is "$1: no record" "" "$record"; is "$1: it is not run here instead" "$DESK $PACKAGE" "$ran"
}

green; push
is "green: the push goes on" 0 "$rc"; [ "$rc" -eq 0 ] || printf "  %s\n" "$out"
is "green: only the laptop's list and the Linux packages run here" "$DESK $PACKAGE" "$ran"
is "green: both systems are asked about the tag's commit" "macos $(g rev-parse HEAD)"$'\n'"linux $(g rev-parse HEAD)" "$(cat "$ASKED")"
is "green: doctor leaves the hooks' tests out" --staged "$doctor"
contains "green: doctor gets every file" " $GUARD " "$(cat "$DOCTOR_ARGS") "
is "green: the record: a suite" "GitHub, macOS|${LINK}macos" "$(place_of "$OWN")"
is "green: the record: a hook" "GitHub, macOS|${LINK}macos" "$(place_of "$GUARD")"
is "green: the record: a suite of the laptop" "this computer, now|" "$(place_of "$DESK")"
push_again
is "again: the push goes on" 0 "$rc"
is "again: nothing is run here twice" "" "$ran$doctor"

# a doctor without the hooks' tests proves less than a full one
push_again AGENT_KIT_RELEASE_ALL_HERE=1
is "every suite here: goes on" 0 "$rc"
is "every suite here: the full doctor runs, whatever passed before" 1 "$(wc -l <"$DOCTOR_ARGS" | tr -d ' ')"
is "every suite here: with the hooks' tests" "" "$doctor"
is "every suite here: GitHub is not asked" "" "$(cat "$ASKED")"
push_again
is "a full doctor counts for the smaller one" "0|" "$rc|$doctor"

# --- what refuses the push
passes macos "$LIVE" "$GUARD" "$NOTE"; push
refused "a suite without a pass" "$OWN"
(cd "$repo" && kit/bin/checks/check-ledger record "$OWN" "$DESK" "$PACKAGE"); push_again
is "a pass in the ledger does not stand in for the one on GitHub: refused" 1 "$rc"
contains "a pass in the ledger: the suite is named" "  $OWN" "$out"
is "a pass in the ledger: no record" "" "$record"
green; push_again
is "with the pass on GitHub too: goes on" 0 "$rc"
is "with both: GitHub is the place" "GitHub, macOS|${LINK}macos" "$(place_of "$OWN")"
is "a suite of the laptop may count from the ledger" "this computer, before|" "$(place_of "$DESK")"
passes macos "$OWN" "$LIVE" "$GUARD"; push
refused "a hook without a pass" "$NOTE"
passes macos "$OWN" "$GUARD" "$NOTE"; push
refused "a live suite without a pass" "$LIVE"
: >"$SAYS/macos"; push
refused "an empty answer" "$OWN"
green; push BAD_SYSTEM=macos
refused "an answer that ended with an error" "$OWN"
passes macos "$LIVE" "$GUARD" "$NOTE"; passes linux "$DOC" "$OWN"; push
refused "a pass on Linux only" "$OWN"
green; push BAD_SUITE="$DESK"
is "a suite of the laptop that fails: refused" 1 "$rc"
green; push DOCTOR_RC=1
is "a doctor that fails: refused" 1 "$rc"
green; echo "# new" >"$repo/tests/new.test.sh"; g add -A; g commit -qm "a new suite"; push
refused "a new suite that no list names" tests/new.test.sh
g rm -q tests/new.test.sh; g commit -qm "without it"

green; push AGENT_KIT_RELEASE_WAIT=1
is "bin/release check waits for the runs" "macos $(g rev-parse HEAD) --wait" "$(head -n 1 "$ASKED")"
g rm -qr tests/macos; g commit -qm "no Mac suites"; push
is "a commit from before the Mac suites: they run here" "$DESK $PACKAGE $LIVE $OWN" "$ran"
is "and doctor runs the hooks' tests" "" "$doctor"

# --- the real lists and the real split
laptop="$src/bin/laptop-suites.tsv"
is "every line of the real list has a suite and a reason" "" "$(awk -F '\t' -v fields="$LIST_FIELDS" '!/^#/ && (NF != fields || $2 == "" || seen[$1]++ || $1 !~ /^tests\//) { print }' "$laptop")"
parts="$(sed -n 's/^readonly PARTS=\([0-9]*\) .*/\1/p' "$src/tests/macos/suites.sh")"
split="$(part=1; while [ "$part" -le "$parts" ]; do "$src/tests/macos/suites.sh" list "$part"; part=$((part+1)); done | sort)"
lists="$(awk -F '\t' '!/^#/ { print $1 }' "$src/bin/linux-suites.tsv" "$laptop" | sort)"
is "no suite is in two parts" "" "$(uniq -d <<<"$split")"
is "every suite and hook is in a part or on a list" "$(git -C "$src" ls-files 'tests/*.test.sh' 'kit/hooks/*/test.sh' | sort)" "$(printf '%s\n' "$split" "$lists" | sed '/^$/d' | sort)"
exit $((fails > 0))
