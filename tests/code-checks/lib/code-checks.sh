# shellcheck shell=bash
# Shared helpers of the code-checks suites: the lint/ folder is copied to a temp folder, as a project copies it, and the
# real command runs on throwaway git repositories. Python and shell files need no linter, so most suites use those.
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# shellcheck source=../../lib/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/lib.sh"

# the command treats a missing history as an error in CI: every suite behaves as on a person's machine unless it sets CI
unset CI NODE_PATH

readonly EXIT_CLEAN=0 EXIT_FINDINGS=1 EXIT_BROKEN=2
readonly FINDING_PREFIX='code-checks: ' NOTE_PREFIX='note:'
readonly CONFIG_NAME=agent-kit.json LITERALS_BASELINE=literals-baseline.json VUE_BASELINE=vue-template-baseline.json
readonly SHOWN_BYTES=800

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
node_bin="$(mise exec -C "$src" -- which node)" || { echo "  node is not available"; exit 1; }
mkdir -p "$tmp/bin" "$tmp/tmpdir"
ln -s "$node_bin" "$tmp/bin/node"
readonly HOST_PATH="$PATH"
export PATH="$tmp/bin:/usr/bin:/bin"   # no linter on PATH unless a suite adds one

readonly CHECK="$tmp/lint/code-checks.mjs"
[ -f "$src/kit/templates/project/lint/code-checks.mjs" ] || { echo "  kit/templates/project/lint/code-checks.mjs does not exist"; exit 1; }
cp -R "$src/kit/templates/project/lint" "$tmp/lint"
echo '{"type":"module"}' >"$tmp/package.json"

# --- building a repository ----------------------------------------------------------------------------------------------
new_repo() { R="$tmp/repo-$1"; rm -rf "${R:?}"; mkdir -p "$R"; git -C "$R" init -q; }
# put PATH LINE...
put() { local path="$1"; shift; mkdir -p "$(dirname "$R/$path")"; printf '%s\n' "$@" >"$R/$path"; }
# calls PATH VALUE COUNT: a Python file with COUNT lines that each hold the string VALUE
calls() {
  local i; mkdir -p "$(dirname "$R/$1")"
  for ((i = 1; i <= $3; i++)); do printf 'send("%s")\n' "$2"; done >"$R/$1"
}
settings() { printf '%s\n' "$1" >"$R/$CONFIG_NAME"; }
stage() { git -C "$R" add -A; }
commit() { stage; git -C "$R" commit -q --allow-empty -m "${1:-change}"; }
# base_commit: what is there now is the base (main); the work goes on a branch
base_commit() { commit base; git -C "$R" checkout -q -b work; }

# --- the baseline file ----------------------------------------------------------------------------------------------------
# entries TEXT: "path:count" of each entry whose key holds TEXT, sorted, joined by spaces; `none` without one
entries() {
  node -e 'const [file, text] = process.argv.slice(1);
    const found = JSON.parse(require("fs").readFileSync(file, "utf8")).violations.filter((v) => v.key.includes(text));
    process.stdout.write(found.map((v) => `${v.path}:${v.count}`).sort().join(" ") || "none");' "$R/$LITERALS_BASELINE" "$1" 2>&1
}
# bump TEXT DELTA [PATH]: edit by hand the first entry whose key holds TEXT
bump() {
  node -e 'const fs = require("fs"); const [file, text, delta, path] = process.argv.slice(1);
    const data = JSON.parse(fs.readFileSync(file, "utf8"));
    const entry = data.violations.find((v) => v.key.includes(text));
    entry.count += Number(delta); if (path) entry.path = path;
    fs.writeFileSync(file, JSON.stringify(data) + "\n");' "$R/$LITERALS_BASELINE" "$1" "$2" "${3:-}"
}

# --- running ----------------------------------------------------------------------------------------------------------------
# run_check NAME [OPTION...]: sets out (stdout), err (stderr), all (both) and rc
run_check() {
  local name="$1"; shift
  out="$(cd "$tmp" && TMPDIR="$tmp/tmpdir" node "$CHECK" "$name" "$R" "$@" 2>"$tmp/stderr")"; rc=$?
  err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"
}
run() { run_check literals "$@"; }

# --- assertions -----------------------------------------------------------------------------------------------------------
fail() { echo "  $1"; fails=$((fails+1)); }
is() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
shown() { head -c "$SHOWN_BYTES" <<<"$all"; }
exits() { [ "$rc" = "$2" ] || fail "$1: expected exit $2, got $rc; output: $(shown)"; }
findings() { grep "^$FINDING_PREFIX" <<<"$out"; }
# clean LABEL: exit 0 and no finding
clean() {
  exits "$1" "$EXIT_CLEAN"
  [ -z "$(findings)" ] || fail "$1: expected no finding, got: $(findings | head -c "$SHOWN_BYTES")"
}
# finds LABEL PATH:LINE [RULE]
finds() {
  grep -qE "^${FINDING_PREFIX}${3:-literal} ${2//./\\.}: ." <<<"$out" || fail "$1: no ${3:-literal} finding at $2 in: $(shown)"
}
no_path() { ! grep -qF -- " $2:" < <(findings) || fail "$1: unexpected finding in $2: $(findings | grep -F -- " $2:")"; }
# says LABEL RULE TEXT...: one finding of that rule holds every TEXT
says() {
  local label="$1" rule="$2" hits want; shift; shift
  hits="$(grep -E "^${FINDING_PREFIX}$rule " <<<"$out")"
  for want in "$@"; do hits="$(grep -F -- "$want" <<<"$hits")"; done
  [ -n "$hits" ] || fail "$label: no '$rule' finding with: $* in: $(shown)"
}
no_rule() { ! grep -qE "^${FINDING_PREFIX}$2 " <<<"$out" || fail "$1: unexpected '$2' finding: $(grep -E "^${FINDING_PREFIX}$2 " <<<"$out")"; }
total() { local n; n="$(findings | grep -c .)"; [ "$n" = "$2" ] || fail "$1: expected $2 findings, got $n: $(findings | head -c "$SHOWN_BYTES")"; }
# broken LABEL [TEXT]: the check could not run: exit 2, a message on stderr (holding TEXT), no finding
broken() {
  exits "$1" "$EXIT_BROKEN"
  [ -n "$err" ] || fail "$1: nothing on stderr"
  [ -z "${2:-}" ] || grep -qF -- "$2" <<<"$err" || fail "$1: stderr lacks '$2': $err"
  total "$1" 0
}

# --- marked fixtures (Go and Swift) -----------------------------------------------------------------------------------
# A line of a fixture that must be reported carries `//~` (or `/*~*/` before a string that runs over lines), one `~`
# per finding. A fixture line without a mark must not be reported.
marks() { awk 'match($0, /\/[\/*]~+/) { for (i = length("//"); i < RLENGTH; i++) print NR }' "$R/$1"; }
reported() { findings | sed -n "s|^${FINDING_PREFIX}literal $1:\([0-9]*\): .*|\1|p" | sort -n; }
# marked LABEL PATH...: the findings are the marked lines of these files, and there are no others
marked() {
  local label="$1" path want got all_marks=0; shift
  for path in "$@"; do
    want="$(marks "$path")"; got="$(reported "$path")"
    [ "$want" = "$got" ] || fail "$label: $path: lines only marked (<) or only reported (>): $(diff <(echo "$want") <(echo "$got") | grep '^[<>]' | tr '\n' ' ')"
    all_marks=$((all_marks + $(grep -c . <<<"$want")))
  done
  total "$label: no other finding" "$all_marks"
  if [ "$all_marks" -gt 0 ]; then exits "$label" "$EXIT_FINDINGS"; else exits "$label" "$EXIT_CLEAN"; fi
}
# source_file PATH: stdin into PATH of the repository
source_file() { mkdir -p "$(dirname "$R/$1")"; cat >"$R/$1"; }
