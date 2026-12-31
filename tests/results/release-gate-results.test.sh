#!/usr/bin/env bash
# bin/release-gate reads the result of every suite it asked for. The push is refused, although the runner exits 0, when a result
# is missing, doubled, malformed, for a suite nobody asked for, or SKIP (a tool is missing). A suite that can lack a tool and a
# live suite run at every release, whatever the ledger says. A Linux suite may be pending on another system only. A tag without
# suites is refused. Fixture repo and stub runner: it prints the lines in $RESULTS, `ALL` standing for a pass of each suite.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW
export ASKED="$tmp/asked" RESULTS="$tmp/results" RUNNER_RC=0
readonly NO_COMMIT=0000000000000000000000000000000000000000
readonly A=tests/a.test.sh B=tests/b.test.sh TOOL=tests/tool.test.sh LIVE=tests/live/net.test.sh LINUX=tests/linux-x.test.sh
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/tests/live" "$repo/kit/bin/checks"
cp "$src/bin/release-gate" "$repo/bin/"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
cat >"$repo/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
readonly RESULT_PROTOCOL=2
printf '%s\n' "$@" >"$ASKED"
while IFS= read -r line; do
  if [ "$line" = ALL ]; then for t in "$@"; do echo "pass $t 3s"; done; else echo "$line"; fi
done <"$RESULTS"
exit "$RUNNER_RC"
STUB
chmod +x "$repo/tests/run.sh"
echo '# a' >"$repo/$A"; echo '# b' >"$repo/$B"; g add -A; g commit -qm base
for system in Darwin Linux; do
  mkdir -p "$tmp/$system"; printf '#!/bin/sh\necho %s\n' "$system" >"$tmp/$system/uname"; chmod +x "$tmp/$system/uname"
done
# macOS's awk refuses a line break in a -v value, and the awks of Linux take it: here every awk refuses it.
real_awk="$(command -v awk)"
for system in Darwin Linux; do
  { printf '#!/usr/bin/env bash\nreadonly REAL_AWK=%s\n' "$real_awk"; cat <<'STUB'; } >"$tmp/$system/awk"
readonly EXIT_AWK=2
flag=""
for arg in "$@"; do
  if [ "$flag" = -v ]; then case "$arg" in *$'\n'*) echo "awk: newline in string" >&2; exit "$EXIT_AWK" ;; esac; fi
  flag="$arg"
done
exec "$REAL_AWK" "$@"
STUB
  chmod +x "$tmp/$system/awk"
done
system=Linux
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
results() { printf '%s\n' "$@" >"$RESULTS"; }
push() {   # push: HEAD as a tag; sets out and rc
  : >"$ASKED"; g tag -f now >/dev/null
  out="$(cd "$repo" && printf 'refs/tags/now %s refs/tags/now %s\n' "$(g rev-parse HEAD)" "$NO_COMMIT" | PATH="$tmp/$system:$PATH" bin/release-gate 2>&1)"; rc=$?
}
asked() { sort "$ASKED" | tr '\n' ' ' | sed 's/ $//'; }
ledger() { ( cd "$repo" && kit/bin/checks/check-ledger "$@" ); }
missing() { ledger missing "$@" | tr '\n' ' ' | sed 's/ $//'; }

# refused LABEL TEXT LINE...: these result lines refuse the push with TEXT, and nothing is recorded as a pass
refused() {
  local label="$1" text="$2"; shift; shift
  results "$@"; push
  check "$label" 1 "$rc"; contains "$label" "$text" "$out"; contains "$label" "push refused" "$out"
  is "$label: no pass recorded" "$A $B" "$(missing $A $B)"
}
refused "a missing result" "no result for $B" "pass $A 3s"
refused "no result at all" "no result for $A" "check lock: waited 1s"
refused "two results for one suite" "two results for $A" ALL "pass $A 3s"
refused "a result nobody asked for" "not asked for: tests/c.test.sh" ALL "pass tests/c.test.sh 3s"
refused "a line without a time" "malformed result line" "pass $A 3s" "pass $B"
refused "a pending suite that is no Linux suite" "belongs here" "PENDING $A 3s" "PENDING $B 3s"

results "pass $A 3s" "SKIP $B 3s" "  suite-incomplete: no such tool"; push
check "a suite that lacks a tool, runner green" 1 "$rc"; contains "it says why" "lacks a tool" "$out"
is "its sibling is recorded" "$B" "$(missing $A $B)"
results ALL; RUNNER_RC=1; push; RUNNER_RC=0
check "every line a pass, runner red" 1 "$rc"; is "every line a pass, runner red: none recorded for b" "$B" "$(missing $B)"
push; check "all pass" 0 "$rc"; is "all pass: recorded" "" "$(missing $A $B)"

# a second release of the same files asks for nothing
g commit -q --allow-empty -m again
push; check "nothing changed" 0 "$rc"; is "nothing is asked for" "" "$(asked)"

# a suite that can lack a tool, and a live one, run again on the same files; the rest does not
printf 'incomplete %s\n' '"no such tool"' >"$repo/$TOOL"; echo '# live' >"$repo/$LIVE"; g add -A; g commit -qm tools
push; check "the first release with them" 0 "$rc"
is "both have a pass" "" "$(missing $TOOL $LIVE)"
push; check "the same files again" 0 "$rc"
is "only those two run, once each" "$LIVE $TOOL" "$(asked)"
results "pass $LIVE 3s" "SKIP $TOOL 3s"; push
check "an old pass does not stand in for a missing tool" 1 "$rc"
is "the old pass is gone" "$TOOL" "$(missing $TOOL)"

# a Linux suite: pending on a Mac is named with the commit and not recorded; on Linux it is no result
g rm -q $TOOL $LIVE; echo '# linux' >"$repo/$LINUX"; g add -A; g commit -qm linux
results "PENDING $LINUX 3s"; system=Darwin; push
check "a Mac: a pending Linux suite" 0 "$rc"
contains "a Mac: names the suite" "  $LINUX" "$out"; contains "a Mac: names the commit" "Run them there on $(g rev-parse HEAD)" "$out"
is "a Mac: no pass recorded" "$LINUX" "$(missing $LINUX)"
system=Linux; push; check "Linux: a pending Linux suite" 1 "$rc"

g rm -q $A $B $LINUX; g commit -qm "no suites"
push; check "a tag without suites" 1 "$rc"; contains "a tag without suites" "has no suite" "$out"
is "no worktree left behind" 1 "$(g worktree list | wc -l | tr -d ' ')"
end_suite "$fails"
