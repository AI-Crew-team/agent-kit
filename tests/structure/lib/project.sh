# shellcheck shell=bash
# Shared helpers of the structure check's suites: throwaway git repositories and assertions on the command's output.
# A suite sources this file first, builds a repository with new_repo, stages it and runs the real command with run.
# Repositories that are only staged have no commit, so the history check cannot resolve a base and the state check runs alone.
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# shellcheck source=../../lib/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/lib.sh"

# the command treats a missing history as an error in CI: every suite behaves as on a person's machine unless it sets CI
unset CI

readonly PROGRAM_DIR="$src/kit/templates/project/structure"
readonly CHECK="$PROGRAM_DIR/check-structure.mjs" WRAPPER="$PROGRAM_DIR/check-structure.sh"
readonly CONFIG_NAME=agent-kit.json BASELINE_NAME=structure-baseline.json
readonly LIMIT=12 OVER=13
readonly EXIT_CLEAN=0 EXIT_FINDINGS=1 EXIT_BROKEN=2
readonly FINDING_PREFIX='check-structure: ' NOTE_PREFIX='note:'
readonly RULES='folder-size|folder-size-tests|family-name|family-depth|module-layer|module-entry|test-place|no-profile|unknown-profile|unsupported-source|unowned-build|unowned|stale-setting|exclusion-hides-program|stale-baseline|baseline-growth|stale-exception'
readonly SHOWN_BYTES=600

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
[ -f "$CHECK" ] || { echo "  $CHECK does not exist"; fails=$((fails+1)); }

# --- building a repository ----------------------------------------------------------------------------------------------
new_repo() { R="$tmp/repo-$1"; rm -rf "${R:?}"; mkdir -p "$R"; git -C "$R" init -q; }
# files DIR COUNT SUFFIX [STEM]: COUNT files STEM<n>SUFFIX in DIR (STEM defaults to f), each with its own content
files() {
  local dir="$1" suffix="$3" stem="${4:-f}" i
  mkdir -p "$R/$dir"
  for ((i = 1; i <= $2; i++)); do printf '// %s\n' "$dir/$stem$i$suffix" >"$R/$dir/$stem$i$suffix"; done
}
# put PATH [LINE...]: one file with these lines (its own path when there are none)
put() {
  local path="$1"; shift
  mkdir -p "$(dirname "$R/$path")"
  [ $# -gt 0 ] || set -- "// $path"
  printf '%s\n' "$@" >"$R/$path"
}
settings() { printf '%s\n' "$1" >"$R/$CONFIG_NAME"; }
flat() { settings "{\"layout\":{\"profile\":\"$1\"}}"; }
stage() { git -C "$R" add -A; }
commit() { stage; git -C "$R" commit -q --allow-empty -m "${1:-change}"; }
# base_commit: what is there now is the base (main); the work goes on a branch
base_commit() { commit base; git -C "$R" checkout -q -b work; }
# write_baseline VIOLATIONS [EXCEPTIONS]: each a comma-separated list of JSON objects
write_baseline() { printf '{"version":1,"exceptions":[%s],"violations":[%s]}\n' "${2:-}" "${1:-}" >"$R/$BASELINE_NAME"; }
violation() { printf '{"rule":"%s","path":"%s","count":%s}' "$1" "$2" "$3"; }
drop_baseline() { rm -f "${R:?}/${BASELINE_NAME:?}"; }

# entry RULE PATH: the count in the baseline file, or `none`
entry() {
  node -e 'const [file, rule, path] = process.argv.slice(1);
    const found = JSON.parse(require("fs").readFileSync(file, "utf8")).violations.find((v) => v.rule === rule && v.path === path);
    process.stdout.write(found ? String(found.count) : "none");' "$R/$BASELINE_NAME" "$1" "$2" 2>&1
}
# exception PATH FIELD: a field of a Go exception in the baseline file, or `none`
exception() {
  node -e 'const [file, path, field] = process.argv.slice(1);
    const found = JSON.parse(require("fs").readFileSync(file, "utf8")).exceptions.find((e) => e.path === path);
    process.stdout.write(found ? String(found[field]) : "none");' "$R/$BASELINE_NAME" "$1" "$2" 2>&1
}

# --- running ------------------------------------------------------------------------------------------------------------
# run [OPTION...]: sets out (stdout), err (stderr), all (both) and rc
run() {
  out="$(node "$CHECK" "$R" "$@" 2>"$tmp/stderr")"; rc=$?
  err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"
}
checked() { stage; run "$@"; }

# --- assertions ---------------------------------------------------------------------------------------------------------
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
fail() { echo "  $1"; fails=$((fails+1)); }
findings() { grep -E "^${FINDING_PREFIX}($RULES) " <<<"$out"; }
exits() { [ "$rc" = "$2" ] || fail "$1: expected exit $2, got $rc; output: $(head -c "$SHOWN_BYTES" <<<"$all")"; }
# clean LABEL: exit 0 and nothing printed but notes
clean() {
  exits "$1" "$EXIT_CLEAN"
  local other; other="$(grep -v -e "^$NOTE_PREFIX" -e '^$' <<<"$all")"
  [ -z "$other" ] || fail "$1: expected only notes, got: $(head -c "$SHOWN_BYTES" <<<"$other")"
}
# lines_of RULE PATH: the findings of that rule at exactly that path, each from after the path
lines_of() {
  local line head="$FINDING_PREFIX$1 $2: "
  while IFS= read -r line; do
    if [[ "$line" == "$head"* ]]; then printf '%s\n' "${line#"$head"}"; fi
  done <<<"$out"
}
finds() { [ -n "$(lines_of "$2" "$3")" ] || fail "$1: no '$2' finding at '$3' in: $(head -c "$SHOWN_BYTES" <<<"$all")"; }
has_number() { grep -qE "(^|[^0-9])$2([^0-9]|$)" <<<"$1"; }
# counts LABEL RULE PATH NUMBER...: that finding, and its message holds each number
counts() {
  local label="$1" rest; rest="$(lines_of "$2" "$3")"
  finds "$label" "$2" "$3"
  shift; shift; shift
  local n; for n in "$@"; do has_number "$rest" "$n" || fail "$label: message lacks the number $n: $rest"; done
}
# rule_says LABEL RULE TEXT...: one finding of that rule holds every TEXT, wherever it is reported
rule_says() {
  local label="$1" rule="$2" hits want; shift; shift
  hits="$(grep -E "^${FINDING_PREFIX}$rule " <<<"$out")"
  for want in "$@"; do hits="$(grep -F -- "$want" <<<"$hits")"; done
  [ -n "$hits" ] || fail "$label: no '$rule' finding with: $* in: $(head -c "$SHOWN_BYTES" <<<"$all")"
}
no_rule() { ! grep -qE "^${FINDING_PREFIX}$2 " <<<"$out" || fail "$1: unexpected '$2' finding: $(grep -E "^${FINDING_PREFIX}$2 " <<<"$out")"; }
# no_finding LABEL PATH: nothing is reported at exactly that path
no_finding() {
  local hits; hits="$(findings | grep -F -- " $2: ")"
  [ -z "$hits" ] || fail "$1: unexpected finding at '$2': $hits"
}
total() { local n; n="$(findings | grep -c .)"; [ "$n" = "$2" ] || fail "$1: expected $2 findings, got $n: $(findings)"; }
# broken LABEL [TEXT]: the check could not run: exit 2, a message on stderr (holding TEXT), no finding
broken() {
  exits "$1" "$EXIT_BROKEN"
  [ -n "$err" ] || fail "$1: nothing on stderr"
  [ -z "${2:-}" ] || grep -qF -- "$2" <<<"$err" || fail "$1: stderr lacks '$2': $err"
  total "$1" 0
}
