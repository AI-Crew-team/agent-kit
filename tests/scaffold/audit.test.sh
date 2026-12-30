#!/usr/bin/env bash
# kit/skills/scaffold/scripts/audit.sh, the existing-project audit. Every project is a git repository made in a mktemp
# folder. The script reads manifests and file names only; no network (the vulnerability check and the tool replacement are
# injected commands), no package manager, no account.
#
# Interface these tests fix (the builder implements exactly this):
#   audit.sh scan DIR [--track technical|non-technical]   read-only; one line per finding: KIND<TAB>ID<TAB>SIZE<TAB>TEXT.
#     Exit 0 with or without findings; exit 2 and a stderr message for a missing DIR, a DIR that is no git repository, a bad flag.
#     Critical ids: eol-runtime, vulnerable-dependency (AGENT_KIT_AUDIT_VULN_CMD, sh -c in DIR, non-zero exit), secret-in-repo
#     (gitleaks, never prints the value), no-lockfile, no-check. Improvements: no-linter, no-formatter, no-test-runner,
#     replace-eslint (all small), migrate-framework (large). End-of-life data: references/eol.json.
#   audit.sh fix DIR --check CMD   applies small fixes; only replace-eslint here: AGENT_KIT_AUDIT_REPLACE_CMD, then CMD.
#     CMD passes: "kept: replace-eslint" and the change is COMMITTED (adapt's committed-layout step refuses a dirty tree).
#     CMD fails: revert, "reverted: replace-eslint (check failed)", "item: <title>", the title goes to `scripts/tracker.sh new M` on
#     stdin, with AGENT_KIT_LANIFY_WRITE=1; with no scripts/tracker.sh, or when it refuses, the title is appended to PENDING_FILE. Dirty tree or no commit: exit 2.
#     fix also handles no-linter, no-formatter, no-test-runner and no-lockfile: each adds the house tool (the Vue row:
#     oxlint, oxfmt, vitest; the lockfile through the package manager), is kept (committed) or reverted like replace-eslint, and
#     prints a "kept:" or "reverted:" line with its id.
#   no or unknown subcommand: exit 2, usage on stderr; --help: exit 0, names scan and fix.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/old-gitleaks.sh
source "$src/tests/lib/old-gitleaks.sh"
readonly EXIT_OK=0 EXIT_USAGE=2
readonly NODE_SUPPORTED=99 GO_SUPPORTED=99
readonly ID_COLS="1,2" COLS=4
readonly NODE_FALLBACK=14 GO_FALLBACK=1 PY_FALLBACK=6
readonly FRAMEWORK_FALLBACK="@angular/core"
readonly CRITICAL_IDS="eol-runtime vulnerable-dependency secret-in-repo no-lockfile no-check"
readonly TOOL_WORDS="eslint oxlint prettier oxfmt biome vitest jest mocha pnpm npm yarn gitleaks govulncheck node nodejs golangci-lint ruff lockfile"
readonly FAKE_A="wJalrXUtnFEMI" FAKE_B="K7MDENG" FAKE_C="bPxRfiCYzR3dKq8Lm2"
readonly SECRET_VALUE_PART="${FAKE_A}/${FAKE_B}/${FAKE_C}"
readonly SECRET_KEY_PART="IOSFODNN7EXAMPLE"
readonly REPLACE_TITLE_WORDS="eslint"
readonly PENDING_FILE="private/pending-items.txt"
readonly SMALL_IDS="no-linter no-formatter no-test-runner no-lockfile"
readonly HOUSE_DEPS="oxlint oxfmt vitest"
readonly LOCKFILE_NAME="pnpm-lock.yaml"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR AGENT_KIT_AUDIT_REPLACE_CMD
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
export AGENT_KIT_AUDIT_VULN_CMD="true"
export AGENT_KIT_PACKAGE_LIB="$tmp/no-package"

au="$src/kit/skills/scaffold/scripts/audit.sh"
eol="$src/kit/skills/scaffold/references/eol.json"
[ -f "$au" ] || { echo "  audit.sh: $au does not exist"; exit 1; }
[ -f "$eol" ] || { echo "  references/eol.json does not exist"; fails=$((fails+1)); }
node_eol="$(jq -r '.node[0] // empty' "$eol" 2>/dev/null)"; node_eol="${node_eol:-$NODE_FALLBACK}"
go_eol="$(jq -r '.go[0] // empty' "$eol" 2>/dev/null)"; go_eol="${go_eol:-$GO_FALLBACK}"
py_eol="$(jq -r '.python[0] // empty' "$eol" 2>/dev/null)"; py_eol="${py_eol:-$PY_FALLBACK}"
fw_name="$(jq -r '.framework_majors | if type == "object" then (keys_unsorted[0]) elif type == "array" then (.[0] | if type == "object" then (.name // .framework // keys_unsorted[0]) else . end) else empty end' "$eol" 2>/dev/null)"
fw_name="${fw_name:-$FRAMEWORK_FALLBACK}"

# run_au ARGS...: sets out, err, rc.
run_au() { out="$(bash "$au" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
# ids KIND: the sorted ids of the lines of KIND in $out, one line.
ids() { awk -F'\t' -v k="$1" '$1 == k {print $2}' <<<"$out" | sort | tr '\n' ' ' | sed 's/ $//'; }
want() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }

# mk NAME: an empty repository with one commit; sets r.
mk() { r="$tmp/$1"; mkdir -p "$r"; git -C "$r" init -q -b main; printf 'readme\n' >"$r/README.md"; git -C "$r" add -A; git -C "$r" commit -q -m init; }
commit_all() { git -C "$r" add -A; git -C "$r" commit -q -m more; }
# base_web NAME: a clean web project: lockfile, test script, vitest, prettier, oxlint, a supported runtime.
base_web() {
  mk "$1"
  printf '{"name":"x","scripts":{"test":"vitest run"},"devDependencies":{"vitest":"1.0.0","prettier":"3.0.0","oxlint":"1.0.0"}}\n' >"$r/package.json"
  printf 'lockfile\n' >"$r/pnpm-lock.yaml"
  printf '%s\n' "$NODE_SUPPORTED" >"$r/.nvmrc"
  commit_all
}
# crit NAME: scan $r and require exactly the critical ids given after NAME.
crit() { local label="$1"; shift; run_au scan "$r"; check "$label exit" "$EXIT_OK" "$rc"; want "$label critical ids" "$*" "$(ids critical)"; }

# --- usage
run_au; check "no subcommand" "$EXIT_USAGE" "$rc"; [ -n "$err" ] || { echo "  no subcommand: no usage on stderr"; fails=$((fails+1)); }
run_au bogus; check "unknown subcommand" "$EXIT_USAGE" "$rc"
run_au --help; check "--help" "$EXIT_OK" "$rc"; contains "--help" "scan" "$out"; contains "--help" "fix" "$out"
run_au scan "$tmp/nope"; check "missing dir" "$EXIT_USAGE" "$rc"; [ -n "$err" ] || { echo "  missing dir: no message on stderr"; fails=$((fails+1)); }
mkdir -p "$tmp/plain"; run_au scan "$tmp/plain"; check "not a git repository" "$EXIT_USAGE" "$rc"
base_web usage; run_au scan "$r" --bogus; check "bad flag" "$EXIT_USAGE" "$rc"
run_au scan "$r" --track other; check "bad track" "$EXIT_USAGE" "$rc"

# --- clean and empty
base_web clean; run_au scan "$r"; check "clean" "$EXIT_OK" "$rc"; want "clean prints nothing" "" "$out"
before="$(git -C "$r" status --porcelain)"; want "scan leaves the tree alone" "" "$before"
mk nomanifest; run_au scan "$r"; check "no manifest" "$EXIT_OK" "$rc"; want "no manifest prints nothing" "" "$out"

# --- one fixture per critical finding
base_web eol-node; printf '%s\n' "$node_eol" >"$r/.nvmrc"; commit_all
crit "eol-runtime (.nvmrc)" eol-runtime
base_web eol-engines; rm "$r/.nvmrc"; jq --arg v ">=$node_eol" '.engines.node = $v' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; commit_all
crit "eol-runtime (engines.node)" eol-runtime
base_web eol-nodever; printf 'v%s.1.0\n' "$node_eol" >"$r/.node-version"; rm "$r/.nvmrc"; commit_all
crit "eol-runtime (.node-version)" eol-runtime
mk eol-go; printf 'module x\n\ngo 1.%s\n' "$go_eol" >"$r/go.mod"; printf 'package x\n' >"$r/x.go"; printf 'package x\n' >"$r/x_test.go"; commit_all
crit "eol-runtime (go.mod)" eol-runtime
mk eol-py; printf '[project]\nname = "x"\nrequires-python = ">=3.%s"\n' "$py_eol" >"$r/pyproject.toml"; printf '3.%s\n' "$py_eol" >"$r/.python-version"; printf 'def test_x(): pass\n' >"$r/x.test.py"; commit_all
run_au scan "$r"; check "eol python exit" "$EXIT_OK" "$rc"
case " $(ids critical) " in *" eol-runtime "*) ;; *) echo "  eol-runtime (python): not reported (got '$(ids critical)')"; fails=$((fails+1)) ;; esac
base_web supported-go; rm "$r/package.json" "$r/pnpm-lock.yaml" "$r/.nvmrc"; printf 'module x\n\ngo 1.%s\n' "$GO_SUPPORTED" >"$r/go.mod"; printf 'package x\n' >"$r/x_test.go"; commit_all
crit "supported go runtime"

base_web vuln; export AGENT_KIT_AUDIT_VULN_CMD="pwd >$tmp/log/vuln-cwd; exit 1"
crit "vulnerable-dependency" vulnerable-dependency
want "vuln command runs in DIR" "$r" "$(cat "$tmp/log/vuln-cwd" 2>/dev/null)"
export AGENT_KIT_AUDIT_VULN_CMD="exit 0"; crit "vuln command passes"
export AGENT_KIT_AUDIT_VULN_CMD="true"

# with no command injected the lockfile picks the tool. A version manager's shim of it, with no version set, is no tool
unset AGENT_KIT_AUDIT_VULN_CMD
mkdir -p "$tmp/shim" "$tmp/answers"
printf '#!/bin/sh\necho "No version is set for shim: pnpm" >&2\nexit 1\n' >"$tmp/shim/pnpm"
printf '#!/bin/sh\n[ "$1" != --version ] || exit 0\nexit 1\n' >"$tmp/answers/pnpm"
chmod +x "$tmp/shim/pnpm" "$tmp/answers/pnpm"
base_web vuln-shim
PATH="$tmp/shim:$PATH" crit "a pnpm shim is a missing tool"
PATH="$tmp/answers:$PATH" crit "a pnpm that answers and reports" vulnerable-dependency
export AGENT_KIT_AUDIT_VULN_CMD="true"

base_web secret
printf 'aws_access_key_id = AKIA%s\naws_secret_access_key = %s\n' "$SECRET_KEY_PART" "$SECRET_VALUE_PART" >"$r/config.txt"; commit_all
crit "secret-in-repo (tracked)" secret-in-repo
for track in technical non-technical; do
  run_au scan "$r" --track "$track"
  ! grep -qF -e "$SECRET_VALUE_PART" -e "$SECRET_KEY_PART" <<<"$out$err" || { echo "  secret-in-repo ($track): the output holds the secret"; fails=$((fails+1)); }
done
base_web secret-wt; printf 'aws_access_key_id = AKIA%s\naws_secret_access_key = %s\n' "$SECRET_KEY_PART" "$SECRET_VALUE_PART" >"$r/config.txt"
crit "secret-in-repo (working tree)" secret-in-repo

base_web two-objects; printf '{"name":"x","scripts":{"test":"true"}} {}\n' >"$r/package.json"; commit_all
crit "no-check (package.json holds more than one object)" no-check

base_web nolock; git -C "$r" rm -q pnpm-lock.yaml; git -C "$r" commit -q -m nolock
crit "no-lockfile" no-lockfile
for lf in package-lock.json yarn.lock bun.lock bun.lockb; do
  base_web "lock-$lf"; git -C "$r" rm -q pnpm-lock.yaml; printf 'x\n' >"$r/$lf"; commit_all
  crit "lockfile $lf accepted"
done
mk go-nolock; printf 'module x\n\ngo 1.%s\n\nrequire example.com/y v1.0.0\n' "$GO_SUPPORTED" >"$r/go.mod"; printf 'package x\n' >"$r/x_test.go"; commit_all
crit "no-lockfile (go.mod with require, no go.sum)" no-lockfile
mk go-norequire; printf 'module x\n\ngo 1.%s\n' "$GO_SUPPORTED" >"$r/go.mod"; printf 'package x\n' >"$r/x_test.go"; commit_all
crit "go.mod without require needs no go.sum"

base_web nocheck; jq 'del(.scripts.test) | del(.devDependencies.vitest)' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; commit_all
crit "no-check" no-check
base_web check-file; jq 'del(.scripts.test)' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; printf 'x\n' >"$r/a.spec.ts"; commit_all
crit "a *.spec.* file counts as a check"
base_web check-dir; jq 'del(.scripts.test)' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; mkdir -p "$r/tests"; printf 'x\n' >"$r/tests/a.js"; commit_all
crit "a tests folder counts as a check"
mk go-nocheck; printf 'module x\n\ngo 1.%s\n' "$GO_SUPPORTED" >"$r/go.mod"; printf 'package x\n' >"$r/x.go"; commit_all
crit "no-check (go, no _test.go)" no-check

# --- improvements
mk bare-web; printf '{"name":"x","scripts":{"test":"echo hi"}}\n' >"$r/package.json"; printf 'l\n' >"$r/package-lock.json"; printf '%s\n' "$NODE_SUPPORTED" >"$r/.nvmrc"; commit_all
run_au scan "$r"; want "bare web improvements" "no-formatter no-linter" "$(ids improvement)"
mk bare-web2; printf '{"name":"x"}\n' >"$r/package.json"; printf 'l\n' >"$r/package-lock.json"; printf '%s\n' "$NODE_SUPPORTED" >"$r/.nvmrc"; mkdir "$r/tests"; printf 'x\n' >"$r/tests/a.js"; commit_all
run_au scan "$r"; want "bare web (no runner, no test script)" "no-formatter no-linter no-test-runner" "$(ids improvement)"
awk -F'\t' '$1 == "improvement" && $3 != "small" {bad=1} END {exit bad}' <<<"$out" || { echo "  improvements no-linter/no-formatter/no-test-runner are not small"; fails=$((fails+1)); }
base_web biome; jq '.devDependencies = {"@biomejs/biome":"1.0.0","vitest":"1.0.0"}' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; commit_all
run_au scan "$r"; want "biome covers linter and formatter" "" "$(ids improvement)"

base_web eslint; jq '.devDependencies = {"eslint":"9.0.0","vitest":"1.0.0","prettier":"3.0.0"}' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; commit_all
run_au scan "$r"; contains "replace-eslint" "replace-eslint" "$out"
awk -F'\t' '$2 == "replace-eslint" && $1 == "improvement" && $3 == "small" {ok=1} END {exit !ok}' <<<"$out" || { echo "  replace-eslint is not an improvement of size small"; fails=$((fails+1)); }
want "replace-eslint is no critical finding" "" "$(ids critical)"

base_web framework; jq --arg f "$fw_name" '.dependencies = {($f): "^1.0.0"}' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"; commit_all
run_au scan "$r"
awk -F'\t' '$2 == "migrate-framework" && $1 == "improvement" && $3 == "large" {ok=1} END {exit !ok}' <<<"$out" || { echo "  migrate-framework (large improvement) not printed for $fw_name at major 1"; fails=$((fails+1)); }

# --- tracks: the same ids and kinds, plain words on the non-technical track
mk many; printf '{"name":"x","devDependencies":{"eslint":"9.0.0"}}\n' >"$r/package.json"; printf '%s\n' "$node_eol" >"$r/.nvmrc"
printf 'aws_access_key_id = AKIA%s\naws_secret_access_key = %s\n' "$SECRET_KEY_PART" "$SECRET_VALUE_PART" >"$r/config.txt"; commit_all
export AGENT_KIT_AUDIT_VULN_CMD="exit 1"
tech="$(bash "$au" scan "$r" --track technical 2>/dev/null)"; dflt="$(bash "$au" scan "$r" 2>/dev/null)"
plain="$(bash "$au" scan "$r" --track non-technical 2>/dev/null)"
export AGENT_KIT_AUDIT_VULN_CMD="true"
want "default track is technical" "$tech" "$dflt"
want "same kind and id columns in both tracks" "$(cut -f"$ID_COLS" <<<"$tech")" "$(cut -f"$ID_COLS" <<<"$plain")"
want "all five critical ids on the many fixture" "$(tr ' ' '\n' <<<"$CRITICAL_IDS" | sort | tr '\n' ' ' | sed 's/ $//')" "$(awk -F'\t' '$1 == "critical" {print $2}' <<<"$tech" | sort | tr '\n' ' ' | sed 's/ $//')"
for w in $TOOL_WORDS; do
  texts="$(awk -F'\t' '{print $4}' <<<"$plain")"
  ! grep -qiw -- "$w" <<<"$texts" || { echo "  non-technical text names the tool '$w'"; fails=$((fails+1)); }
done
awk -F"\t" -v cols="$COLS" 'NF != cols || $4 == "" {bad=1} END {exit bad}' <<<"$plain" || { echo "  a non-technical line does not have four tab-separated columns with text"; fails=$((fails+1)); }
text_of() { awk -F'\t' -v i="$2" '$2 == i {print $4}' <<<"$1"; }
grep -qi gitleaks <<<"$(text_of "$tech" secret-in-repo)" || { echo "  technical secret-in-repo text does not name gitleaks"; fails=$((fails+1)); }
grep -qi lockfile <<<"$(text_of "$tech" no-lockfile)" || { echo "  technical no-lockfile text does not name the lockfile"; fails=$((fails+1)); }
re="$(text_of "$tech" replace-eslint)"
{ grep -qi eslint <<<"$re" && grep -qi oxlint <<<"$re"; } || { echo "  technical replace-eslint text does not name eslint and oxlint"; fails=$((fails+1)); }

# --- which gitleaks the secret check runs: the kit's (packaged, else on PATH) where the skill can reach the kit's lib.sh
real_gitleaks="$(type -P gitleaks)"
path_without_gitleaks "$tmp/nogl"
mkdir -p "$tmp/package/bin" "$tmp/profile/skills" "$tmp/alone"
printf '#!/bin/sh\necho "$@" >>"%s"\nexec "%s" "$@"\n' "$tmp/log/packaged" "$real_gitleaks" >"$tmp/package/bin/gitleaks"; chmod +x "$tmp/package/bin/gitleaks"
ln -s "$src/kit/skills/scaffold" "$tmp/profile/skills/scaffold"
cp -R "$src/kit/skills/scaffold" "$tmp/alone/scaffold"
base_web packaged; printf 'aws_access_key_id = AKIA%s\naws_secret_access_key = %s\n' "$SECRET_KEY_PART" "$SECRET_VALUE_PART" >"$r/config.txt"; commit_all
kit_au="$au"
for au in "$kit_au" "$tmp/profile/skills/scaffold/scripts/audit.sh"; do
  : >"$tmp/log/packaged"
  AGENT_KIT_PACKAGE_LIB="$tmp/package" PATH="$tmp/nogl" crit "the packaged gitleaks ($au)" secret-in-repo
  [ -s "$tmp/log/packaged" ] || { echo "  $au: the packaged gitleaks was not run"; fails=$((fails+1)); }
done
au="$tmp/alone/scaffold/scripts/audit.sh"
crit "the skill without the kit uses PATH" secret-in-repo
PATH="$tmp/nogl" crit "no gitleaks is no finding"
au="$kit_au"

# --- fix
STUB_REPLACE="$tmp/replace.sh"
cat >"$STUB_REPLACE" <<'STUB'
#!/bin/sh
jq 'del(.devDependencies.eslint) | .devDependencies.oxlint = "1.0.0"' package.json >package.json.new && mv package.json.new package.json
echo '{}' >.oxlintrc.json
STUB
mk_fix() {
  base_web "$1"; jq '.devDependencies = {"eslint":"9.0.0","vitest":"1.0.0","prettier":"3.0.0"}' "$r/package.json" >"$tmp/p.json"; cp "$tmp/p.json" "$r/package.json"
  mkdir -p "$r/scripts"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"$TRACKER_ARGS"\ncat >>"$TRACKER_LOG"\n' >"$r/scripts/tracker.sh"; chmod +x "$r/scripts/tracker.sh"
  commit_all
}
export TRACKER_LOG="$tmp/log/tracker.log" TRACKER_ARGS="$tmp/log/tracker.args"
export AGENT_KIT_AUDIT_REPLACE_CMD="sh $STUB_REPLACE"

mk_fix fix-pass; head_before="$(git -C "$r" rev-parse HEAD)"; run_au fix "$r" --check "true"
check "fix, check passes" "$EXIT_OK" "$rc"; contains "fix pass" "kept: replace-eslint" "$out"
want "fix pass leaves a clean tree (the change is committed)" "" "$(git -C "$r" status --porcelain)"
[ "$head_before" != "$(git -C "$r" rev-parse HEAD)" ] || { echo "  fix pass: no commit was made"; fails=$((fails+1)); }
git -C "$r" cat-file -e HEAD:.oxlintrc.json 2>/dev/null || { echo "  fix pass: the added file is not in the new commit"; fails=$((fails+1)); }
git -C "$r" show HEAD:package.json 2>/dev/null | jq -e '.devDependencies.oxlint' >/dev/null 2>&1 || { echo "  fix pass: package.json in the commit lacks oxlint"; fails=$((fails+1)); }
[ ! -s "$TRACKER_LOG" ] || { echo "  fix pass: an item was filed"; fails=$((fails+1)); }

# node_modules, ignored or not, never reaches the fix commit and never stops the fix
STUB_REPLACE_NM="$tmp/replace-nm.sh"
{ /bin/cat "$STUB_REPLACE"; printf 'mkdir -p node_modules/pkg && echo x >node_modules/pkg/index.js\n'; } >"$STUB_REPLACE_NM"
for variant in ignored unignored; do
  mk_fix "fix-nm-$variant"
  if [ "$variant" = ignored ]; then printf 'node_modules/\n' >"$r/.gitignore"; commit_all; fi
  head_before="$(git -C "$r" rev-parse HEAD)"
  AGENT_KIT_AUDIT_REPLACE_CMD="sh $STUB_REPLACE_NM" run_au fix "$r" --check "true"
  check "fix, node_modules $variant: exit" "$EXIT_OK" "$rc"; contains "fix, node_modules $variant" "kept: replace-eslint" "$out"
  [ "$head_before" != "$(git -C "$r" rev-parse HEAD)" ] || { echo "  fix, node_modules $variant: no commit was made"; fails=$((fails+1)); }
  want "fix, node_modules $variant: no node_modules path in HEAD" "" "$(git -C "$r" ls-tree -r --name-only HEAD | /usr/bin/grep node_modules)"
  git -C "$r" cat-file -e HEAD:.oxlintrc.json 2>/dev/null || { echo "  fix, node_modules $variant: the added file is not in the commit"; fails=$((fails+1)); }
done

# node_modules at any depth stays out of the fix commit; files tracked at HEAD are left as they are
STUB_REPLACE_NESTED="$tmp/replace-nested.sh"
{ /bin/cat "$STUB_REPLACE"; printf 'mkdir -p sub/node_modules/q && echo x >sub/node_modules/q/new.js\n'; } >"$STUB_REPLACE_NESTED"
STUB_REPLACE_TRACKED="$tmp/replace-tracked.sh"
{ /bin/cat "$STUB_REPLACE"; printf 'echo changed >node_modules/p/i.js && echo x >node_modules/p/new.js\n'; } >"$STUB_REPLACE_TRACKED"
nm_in_commit() { git -C "$r" diff --name-status HEAD~1 HEAD | /usr/bin/grep node_modules; }
for variant in nested-ignored nested-unignored; do
  mk_fix "fix-$variant"
  if [ "$variant" = nested-ignored ]; then printf '/node_modules/\n' >"$r/.gitignore"; commit_all; fi
  head_before="$(git -C "$r" rev-parse HEAD)"
  AGENT_KIT_AUDIT_REPLACE_CMD="sh $STUB_REPLACE_NESTED" run_au fix "$r" --check "true"
  check "fix, $variant: exit" "$EXIT_OK" "$rc"; contains "fix, $variant" "kept: replace-eslint" "$out"
  [ "$head_before" != "$(git -C "$r" rev-parse HEAD)" ] || { echo "  fix, $variant: no commit was made"; fails=$((fails+1)); }
  want "fix, $variant: no node_modules path in the commit" "" "$(nm_in_commit)"
done
mk_fix fix-tracked-nm; mkdir -p "$r/node_modules/p"; echo orig >"$r/node_modules/p/i.js"; commit_all
head_before="$(git -C "$r" rev-parse HEAD)"
AGENT_KIT_AUDIT_REPLACE_CMD="sh $STUB_REPLACE_TRACKED" run_au fix "$r" --check "true"
check "fix, tracked node_modules: exit" "$EXIT_OK" "$rc"; contains "fix, tracked node_modules" "kept: replace-eslint" "$out"
[ "$head_before" != "$(git -C "$r" rev-parse HEAD)" ] || { echo "  fix, tracked node_modules: no commit was made"; fails=$((fails+1)); }
want "fix, tracked node_modules: no A, M or D under node_modules in the commit" "" "$(nm_in_commit)"

mk_fix fix-fail; head_before="$(git -C "$r" rev-parse HEAD)"; pkg_before="$(cat "$r/package.json")"
run_au fix "$r" --check "false"
check "fix, check fails" "$EXIT_OK" "$rc"
contains "fix fail" "reverted: replace-eslint (check failed)" "$out"; contains "fix fail" "item: " "$out"
want "after a revert the tree is clean" "" "$(git -C "$r" status --porcelain)"
want "after a revert package.json is the committed one" "$pkg_before" "$(cat "$r/package.json")"
[ ! -e "$r/.oxlintrc.json" ] || { echo "  fix fail: the file the replacement added is still there"; fails=$((fails+1)); }
want "fix fail keeps the head" "$head_before" "$(git -C "$r" rev-parse HEAD)"
contains "fix fail tracker args" "new M" "$(cat "$TRACKER_ARGS" 2>/dev/null)"
[ -s "$TRACKER_LOG" ] || { echo "  fix fail: no title reached scripts/tracker.sh on stdin"; fails=$((fails+1)); }
title="$(grep '^item: ' <<<"$out" | head -1 | sed 's/^item: //')"
want "the item line is the title on stdin" "$title" "$(head -1 "$TRACKER_LOG" 2>/dev/null)"
grep -qi "$REPLACE_TITLE_WORDS" <<<"$title" || { echo "  fix fail: the item title does not name the replacement"; fails=$((fails+1)); }

mk_fix fix-notracker; rm "$r/scripts/tracker.sh"; commit_all
run_au fix "$r" --check "false"; check "fix fail, no tracker script" "$EXIT_OK" "$rc"
contains "fix fail, no tracker script" "reverted: replace-eslint (check failed)" "$out"
want "clean after revert, no tracker script" "" "$(git -C "$r" status --porcelain)"
pend="$(cat "$r/$PENDING_FILE" 2>/dev/null)"
[ -n "$pend" ] || { echo "  fix fail, no tracker script: the title is not recorded in $PENDING_FILE"; fails=$((fails+1)); }
grep -qi "$REPLACE_TITLE_WORDS" <<<"$pend" || { echo "  fix fail, no tracker script: the pending title does not name the replacement"; fails=$((fails+1)); }

# the Lanify adapter refuses a write without its switch, so the audit sets it; a refused title is kept, never lost
mk_fix fix-switch
printf '#!/usr/bin/env bash\n[ "${AGENT_KIT_LANIFY_WRITE:-}" = 1 ] || exit %s\ncat >>"%s"\n' "$EXIT_USAGE" "$tmp/log/switched" >"$r/scripts/tracker.sh"; commit_all
run_au fix "$r" --check "false"; check "fix fail, a tracker that needs the write switch" "$EXIT_OK" "$rc"
grep -qi "$REPLACE_TITLE_WORDS" "$tmp/log/switched" 2>/dev/null || { echo "  write switch: the title did not reach the tracker"; fails=$((fails+1)); }
[ ! -e "$r/$PENDING_FILE" ] || { echo "  write switch: the title is also in the pending file"; fails=$((fails+1)); }
mk_fix fix-refused; printf '#!/usr/bin/env bash\nexit %s\n' "$EXIT_USAGE" >"$r/scripts/tracker.sh"; commit_all
run_au fix "$r" --check "false"; check "fix fail, the tracker refuses" "$EXIT_OK" "$rc"
grep -qi "$REPLACE_TITLE_WORDS" "$r/$PENDING_FILE" 2>/dev/null || { echo "  refused: the title is not kept in $PENDING_FILE"; fails=$((fails+1)); }
contains "refused: the message says where it is" "$PENDING_FILE" "$err"
want "refused: the tree stays clean" "" "$(git -C "$r" status --porcelain)"

# no linter, no formatter, no test runner, no lockfile: the house tools are added and committed
FBIN="$tmp/fbin"; mkdir -p "$FBIN"
cat >"$FBIN/pnpm" <<'FAKE'
#!/bin/sh
case "$1" in
  install) echo "lockfileVersion: fake" >pnpm-lock.yaml ;;
  add) shift; for a in "$@"; do case "$a" in -*) ;; *) jq --arg n "$a" '.devDependencies[$n] = "1.0.0"' package.json >package.json.new && mv package.json.new package.json ;; esac; done ;;
esac
exit 0
FAKE
chmod +x "$FBIN/pnpm"
mk small; printf '{"name":"x","scripts":{"build":"true"}}\n' >"$r/package.json"; commit_all
scan_small="$(bash "$au" scan "$r" 2>/dev/null | awk -F'\t' '{print $2}' | tr '\n' ' ')"
for i in $SMALL_IDS; do grep -qw -- "$i" <<<"$scan_small" || { echo "  small fixture: scan does not report $i"; fails=$((fails+1)); }; done
head_before="$(git -C "$r" rev-parse HEAD)"
PATH="$FBIN:$PATH" run_au fix "$r" --check "true"
check "fix of the small findings" "$EXIT_OK" "$rc"
for i in $SMALL_IDS; do grep -Eq "^(kept|reverted|skipped): $i" <<<"$out" || { echo "  fix of the small findings: no kept/reverted/skipped line for $i"; fails=$((fails+1)); }; done
contains "fix no-lockfile" "kept: no-lockfile" "$out"
want "fix no-lockfile: the lockfile is in the commit" "$LOCKFILE_NAME" "$(git -C "$r" ls-tree --name-only HEAD -- "$LOCKFILE_NAME")"
want "fix of the small findings leaves a clean tree" "" "$(git -C "$r" status --porcelain)"
[ "$head_before" != "$(git -C "$r" rev-parse HEAD)" ] || { echo "  fix of the small findings: no commit was made"; fails=$((fails+1)); }
for d in $HOUSE_DEPS; do git -C "$r" show HEAD:package.json 2>/dev/null | jq -e --arg d "$d" '.devDependencies[$d]' >/dev/null 2>&1 || { echo "  fix of the small findings: $d is not a dependency in the commit"; fails=$((fails+1)); }; done
mk small-fail; printf '{"name":"x","scripts":{"build":"true"}}\n' >"$r/package.json"; commit_all
PATH="$FBIN:$PATH" run_au fix "$r" --check "false"
check "fix of the small findings, check fails" "$EXIT_OK" "$rc"
contains "fix no-lockfile reverted" "reverted: no-lockfile" "$out"
want "after a failed small fix the tree is clean" "" "$(git -C "$r" status --porcelain)"
[ ! -e "$r/$LOCKFILE_NAME" ] || { echo "  failed no-lockfile fix: the lockfile is still there"; fails=$((fails+1)); }

unset AGENT_KIT_AUDIT_REPLACE_CMD
mk_fix fix-skip; run_au fix "$r" --check "true"
check "fix without replace command" "$EXIT_OK" "$rc"; contains "fix skip" "skipped: replace-eslint (no replace command)" "$out"
want "skip changes nothing" "" "$(git -C "$r" status --porcelain)"
export AGENT_KIT_AUDIT_REPLACE_CMD="sh $STUB_REPLACE"

mk_fix fix-dirty; printf 'more\n' >>"$r/README.md"
run_au fix "$r" --check "true"; check "fix on a dirty tree" "$EXIT_USAGE" "$rc"; contains "dirty tree names the file" "README.md" "$out$err"
mkdir -p "$tmp/nocommit"; git -C "$tmp/nocommit" init -q -b main
run_au fix "$tmp/nocommit" --check "true"; check "fix with no commit" "$EXIT_USAGE" "$rc"
mk_fix fix-nocheck; run_au fix "$r"; check "fix without --check" "$EXIT_USAGE" "$rc"
run_au fix "$tmp/nope" --check "true"; check "fix, missing dir" "$EXIT_USAGE" "$rc"

[ "$fails" -eq 0 ] || exit 1
exit 0
