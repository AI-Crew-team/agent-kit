#!/usr/bin/env bash
# bin/release-gate and GitHub's Linux systems: only a suite that bin/linux-suites.tsv lists may count from there, and only when
# bin/github-passes names it for the tag's commit. Every other suite runs here, and so does a listed one without that pass.
# The record of the release says where each suite passed, with the link. Fixture repo, stub runner and stub github-passes.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW AGENT_KIT_RELEASE_ALL_HERE AGENT_KIT_RELEASE_WAIT
export ASKED="$tmp/asked" LINUX_ASKED="$tmp/linux-asked" LINUX_SAYS="$tmp/linux-says" BAD_SUITE="" LINUX_RC=0
readonly NO_COMMIT=0000000000000000000000000000000000000000
readonly OWN=tests/own.test.sh DOC=tests/doc.test.sh NODE=tests/node.test.sh LIVE=tests/live/net.test.sh
readonly LIST_FIELDS=2 LINK=https://github.com/o/r/actions/runs/1
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/tests/live" "$repo/kit/bin/checks"
cp "$src/bin/release-gate" "$repo/bin/"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
cat >"$repo/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
readonly RESULT_PROTOCOL=2
echo "$*" >>"$ASKED"
bad=0
for t in "$@"; do if [ "$t" = "$BAD_SUITE" ]; then echo "FAIL $t 1s"; bad=1; else echo "pass $t 1s"; fi; done
exit "$bad"
STUB
cat >"$repo/bin/github-passes" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$LINUX_ASKED"
cat "$LINUX_SAYS"
exit "$LINUX_RC"
STUB
chmod +x "$repo/tests/run.sh" "$repo/bin/github-passes"
for t in "$OWN" "$DOC" "$NODE" "$LIVE"; do echo "# $t" >"$repo/$t"; done
printf '# a comment\n%s\ttext\n%s\tnode\n%s\ttext\n' "$DOC" "$NODE" "$LIVE" >"$repo/bin/linux-suites.tsv"
g add -A; g commit -qm base
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# push [NAME=VALUE...]: HEAD as a tag, on a repository that proved nothing yet; sets out, rc, ran (a line per run) and record
push() {
  rm -f "$repo/.git/agent-kit/ledger.tsv" "$repo/.git/agent-kit/releases/"*; push_again "$@"
}
push_again() {
  : >"$ASKED"; : >"$LINUX_ASKED"; g tag -f now >/dev/null
  out="$(cd "$repo" && printf 'refs/tags/now %s refs/tags/now %s\n' "$(g rev-parse HEAD)" "$NO_COMMIT" | env "$@" bin/release-gate 2>&1)"; rc=$?
  ran="$(cat "$ASKED")"; record="$(cat "$repo/.git/agent-kit/releases/"now-*.tsv 2>/dev/null)"
}
passes() { : >"$LINUX_SAYS"; local t; for t in "$@"; do printf '%s\t%s\n' "$t" "$LINK" >>"$LINUX_SAYS"; done; }
place_of() { awk -F '\t' -v suite="$1" '$1 == suite { print $2 "|" $3 }' <<<"$record"; }

passes "$DOC" "$NODE" "$OWN" "$LIVE"
push
is "listed suites with a pass: the push goes on" 0 "$rc"
is "only the others run here, the live one and an unlisted one with a pass on Linux too" "$LIVE $OWN" "$ran"
is "the tag's commit is asked about, without waiting" "linux $(g rev-parse HEAD)" "$(cat "$LINUX_ASKED")"
is "the record: a listed suite" "GitHub, Linux|$LINK" "$(place_of "$DOC")"
is "the record: a suite that ran here" "this computer, now|" "$(place_of "$OWN")"
contains "the run is named" "$LINK" "$out"
push_again
is "again: the push goes on" 0 "$rc"
is "again: a suite that passed here is not run again" "$LIVE" "$ran"
is "again: the record says so" "this computer, before|" "$(place_of "$OWN")"
is "again: a pass on GitHub is asked for again, never kept" "GitHub, Linux|$LINK" "$(place_of "$NODE")"

passes "$DOC"
push
is "a listed suite without a pass runs here" "$LIVE $OWN"$'\n'"$NODE" "$ran"
is "and its place is this computer" "this computer, now|" "$(place_of "$NODE")"
push BAD_SUITE="$NODE"
is "when it fails here, the push is refused" 1 "$rc"
is "and there is no record" "" "$record"

passes "$DOC" "$NODE"
push LINUX_RC=1
is "an answer that ended with an error counts for nothing" "$LIVE $OWN"$'\n'"$DOC $NODE" "$ran"
is "and the push goes on with the runs here" 0 "$rc"
: >"$LINUX_SAYS"; push
is "an empty answer counts for nothing" "$LIVE $OWN"$'\n'"$DOC $NODE" "$ran"

passes "$DOC" "$NODE"
push BAD_SUITE="$OWN"
is "a suite that fails here refuses the push, whatever GitHub says" 1 "$rc"
is "and GitHub is not asked" "" "$(cat "$LINUX_ASKED")"
push AGENT_KIT_RELEASE_ALL_HERE=1
is "the switch runs every suite here" "$DOC $LIVE $NODE $OWN" "$ran"
is "and asks nothing of GitHub" "" "$(cat "$LINUX_ASKED")"
push AGENT_KIT_RELEASE_WAIT=1
is "bin/release check waits for a run that goes on" "linux $(g rev-parse HEAD) --wait" "$(cat "$LINUX_ASKED")"

# The list and the tool come from the tag's commit, and without either every suite runs here.
g rm -q bin/linux-suites.tsv; g commit -qm "no list"; push
is "no list: every suite runs here" "$DOC $LIVE $NODE $OWN" "$ran"

# The real list names suites that are there, once, each with a known reason, and none of tests/live/.
list="$src/bin/linux-suites.tsv"
bad="$(awk -F '\t' -v fields="$LIST_FIELDS" '!/^#/ && ($2 !~ /^(text|node|linux)$/ || NF != fields || seen[$1]++ || $1 ~ /^tests\/live\//) { print }' "$list")"
is "every line of the list is well formed" "" "$bad"
while IFS=$'\t' read -r suite _; do
  case "$suite" in '#'*) ;; *) [ -f "$src/$suite" ] || { echo "  the list names $suite, which is not there"; fails=$((fails+1)); } ;; esac
done <"$list"
exit $((fails > 0))
