#!/usr/bin/env bash
# kit/bin/checks/machine-load prints `<load> <cpus>`: the 1-minute load average and the CPUs online, each a number or the
# word null, always exit 0 and nothing on stderr. Then the `### Check logs` section of kit/docs/stages.md and its jq line.
source "$(dirname "$0")/../lib/lib.sh"
readonly LINUX_LINE='3.25 2.00 1.00 2/300 4242'
readonly SYSCTL_LINE='{ 1.23 1.10 1.00 }'
readonly FAKE_CPUS=6
readonly INTEGER_LINE='7 2.00 1.00 2/300 4242'
readonly -a BAD_LOADS=('abc 1 1' '1.2.3 1 1' '-1.00 1 1' '.5 1 1' '1. 1 1' '1,5 1 1' '')
readonly -a BAD_CPUS=(0 -2 4.5 abc '')
readonly SYSCTL_GARBAGE='{ abc 1.10 1.00 }'
# on Linux without a security module this file opens, and reading it fails
readonly UNREADABLE_FILE=/proc/self/attr/prev
# a loaded row's load per CPU is 6 / 4
readonly LOADED_ROW='{waited_s: 0, ran_s: 30, load_start: 6, load_end: 6, cpus: 4}'
readonly WANT_PER_CPU=1.5
readonly WANT_FAILED_ROWS=3
readonly WANT_UNKNOWN_ROWS=2
readonly SHORT_SHA=7
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
ml="$src/kit/bin/checks/machine-load"

# fake getconf and sysctl: each prints its file, and fails without one. The fake sysctl answers like macOS, with a
# decimal comma unless LC_ALL=C.
fake="$tmp/fake"; mkdir -p "$fake"
cat >"$fake/getconf" <<STUB
#!/bin/sh
[ "\$*" = _NPROCESSORS_ONLN ] || exit 1
[ -f "$tmp/cpus" ] || { echo "getconf: boom" >&2; exit 1; }
cat "$tmp/cpus"
STUB
cat >"$fake/sysctl" <<STUB
#!/bin/sh
[ "\$*" = "-n vm.loadavg" ] || exit 1
[ -f "$tmp/sysctl" ] || { echo "sysctl: boom" >&2; exit 1; }
if [ "\${LC_ALL:-}" = C ]; then cat "$tmp/sysctl"; else tr . , <"$tmp/sysctl"; fi
STUB
chmod +x "$fake/getconf" "$fake/sysctl"
export PATH="$fake:$PATH"
export AGENT_KIT_LOADAVG_FILE="$tmp/loadavg"
unset LC_ALL

# is_line LABEL WANT: one run prints exactly the line WANT, exits 0, and writes nothing on stderr
is_line() {
  local out rc
  out="$("$ml" 2>"$tmp/err")"; rc=$?
  check "$1: exit" 0 "$rc"
  [ "$out" = "$2" ] || { echo "  $1: printed '$out', want '$2'"; fails=$((fails+1)); }
  [ ! -s "$tmp/err" ] || { echo "  $1: stderr: $(cat "$tmp/err")"; fails=$((fails+1)); }
}
set_cpus() { printf '%s\n' "$1" >"$tmp/cpus"; }
set_load() { printf '%s\n' "$1" >"$tmp/loadavg"; }

# --- the Linux file -------------------------------------------------------------------------------------------------
set_cpus "$FAKE_CPUS"; set_load "$LINUX_LINE"; printf '%s\n' "$SYSCTL_LINE" >"$tmp/sysctl"
is_line "Linux form: first field of the load file, not sysctl" "3.25 $FAKE_CPUS"
check "exactly one line" 1 "$("$ml" 2>/dev/null | wc -l | tr -d ' ')"
set_load "$INTEGER_LINE"
is_line "a load without a fraction" "7 $FAKE_CPUS"

# --- the macOS form, when the load file cannot be read -----------------------------------------------------------------
rm -f "$tmp/loadavg"
is_line "macOS form: sysctl vm.loadavg with LC_ALL=C" "1.23 $FAKE_CPUS"
printf '%s\n' "$SYSCTL_GARBAGE" >"$tmp/sysctl"
is_line "macOS form: garbage" "null $FAKE_CPUS"
rm -f "$tmp/sysctl"
is_line "no load file and a failing sysctl" "null $FAKE_CPUS"

# --- garbage load ------------------------------------------------------------------------------------------------------
for bad in "${BAD_LOADS[@]}"; do
  set_load "$bad"
  is_line "garbage load '$bad'" "null $FAKE_CPUS"
done

# --- a load file that opens but cannot be read ---------------------------------------------------------------------------
if [ -f "$UNREADABLE_FILE" ] && [ -r "$UNREADABLE_FILE" ] && ! cat "$UNREADABLE_FILE" >/dev/null 2>&1; then
  AGENT_KIT_LOADAVG_FILE="$UNREADABLE_FILE" is_line "a load file that fails on read" "null $FAKE_CPUS"
else
  echo "  skipped: no file here that opens and fails on read ($UNREADABLE_FILE)"
fi

# --- garbage CPUs ------------------------------------------------------------------------------------------------------
set_load "$LINUX_LINE"
for bad in "${BAD_CPUS[@]}"; do
  set_cpus "$bad"
  is_line "garbage cpus '$bad'" "3.25 null"
done
rm -f "$tmp/cpus"
is_line "a failing getconf" "3.25 null"
rm -f "$tmp/loadavg"
is_line "neither number" "null null"

# --- help ----------------------------------------------------------------------------------------------------------------
out="$("$ml" --help 2>&1)"; rc=$?; check "--help" 0 "$rc"
contains "--help prints the header" "AGENT_KIT_LOADAVG_FILE" "$out"
short="$("$ml" -h 2>&1)"; rc=$?; check "-h" 0 "$rc"
[ "$short" = "$out" ] || { echo "  -h and --help differ"; fails=$((fails+1)); }

# --- stages.md: the fields, and the one jq command ---------------------------------------------------------------------
stages="$src/kit/docs/stages.md"
section="$(awk '/^### Check logs[[:space:]]*$/ { on = 1; next } on && /^##/ && !fence { exit } on && /^```/ { fence = !fence } on' "$stages")"
[ -n "$section" ] || { echo "  stages.md: no section '### Check logs'"; fails=$((fails+1)); }
for word in checks.jsonl test-first.jsonl ran_s load_start load_end cpus waited_s null; do
  contains "stages.md check logs" "$word" "$section"
done
fenced="$(awk '/^```/ { fence = !fence; next } fence' <<<"$section")"
line="$(grep -E '^jq -r ' <<<"$fenced")"
check "stages.md check logs: one fenced jq -r line" 1 "$(grep -cE '^jq -r ' <<<"$fenced")"
case "$line" in
  *' ~/.local/state/agent-kit/checks.jsonl') ;;
  *) echo "  stages.md check logs: the jq line does not end in ~/.local/state/agent-kit/checks.jsonl: '$line'"; fails=$((fails+1)); line="" ;;
esac

# rows: each has its own ts, repo and sha, so the output can name a row by any of them
log="$HOME/.local/state/agent-kit/checks.jsonl"; mkdir -p "$(dirname "$log")"
row() {   # row TS REPO SHA RESULT [EXTRA-JSON]
  local extra="${5:-}"; [ -n "$extra" ] || extra='{}'
  jq -nc --arg ts "$1" --arg repo "$2" --arg sha "$3" --arg r "$4" \
    "{ts: \$ts, repo: \$repo, sha: \$sha, result: \$r, reason: null} + $extra" >>"$log"
}
nulls='{waited_s: 0, ran_s: null, load_start: null, load_end: null, cpus: null}'
row 2026-11-01T09:00:00Z repo-oldpass aaaaaaa1111111 pass
row 2026-11-02T09:00:00Z repo-oldfail bbbbbbb2222222 fail
row 2026-11-03T09:00:00Z repo-newpass ccccccc3333333 pass "$LOADED_ROW"
row 2026-11-04T09:00:00Z repo-newfail ddddddd4444444 fail "$LOADED_ROW"
row 2026-11-05T09:00:00Z repo-nullfail eeeeeee5555555 fail "$nulls"
row 2026-11-06T09:00:00Z repo-nullrefused fffffff6666666 refused "$nulls"
if [ -n "$line" ]; then
  out="$(bash -c "$line" 2>&1)"; rc=$?; check "the jq line runs on old, new and null rows" 0 "$rc"
  # named TS REPO SHA: the output lines that name that row
  named() { grep -F -e "$1" -e "$2" -e "${3:0:$SHORT_SHA}" <<<"$out"; }
  check "the jq line prints one line per failed run" "$WANT_FAILED_ROWS" "$(grep -c . <<<"$out")"
  contains "new failed row: load per CPU" "$WANT_PER_CPU" "$(named 2026-11-04T09:00:00Z repo-newfail ddddddd4444444)"
  contains "old failed row: unknown" "unknown" "$(named 2026-11-02T09:00:00Z repo-oldfail bbbbbbb2222222)"
  contains "null failed row: unknown" "unknown" "$(named 2026-11-05T09:00:00Z repo-nullfail eeeeeee5555555)"
  check "only rows without numbers say unknown" "$WANT_UNKNOWN_ROWS" "$(grep -c unknown <<<"$out")"
  for gone in repo-oldpass repo-newpass repo-nullrefused; do lacks "the jq line leaves out $gone" "$gone" "$out"; done
  lacks "the jq line leaves out passed runs by time" "2026-11-03T09:00:00Z" "$out"
fi

exit "$fails"
