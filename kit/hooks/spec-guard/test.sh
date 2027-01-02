#!/usr/bin/env bash
# Tests for the spec-guard hook: on PreToolUse it denies a commit, or opening a request, that takes an item further while
# its spec is only on this machine (kit-bin/stages/feature-docs check decides), and on SessionStart it says once that a
# project with a tracker and no feature_docs keeps its specs here. Reads the command with push-guard/shell-reader.pl and
# runs under push-guard/guard.sh. Runs no commit: the hook only reads the command text. Exit code = failures.
# shellcheck disable=SC2016
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done   # else the fixture's `git init` writes into the repo of a hook that runs this
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
unset AGENT_KIT_SPEC_GUARD AGENT_KIT_PROJECT AGENT_KIT_LOOP
mkdir -p "$HOME"
readonly RAW_JSON_ARRAY='[1, 2]'
fails=0

repo="$tmp/repo"; other="$tmp/other"
git init -q -b main "$repo"; cd "$repo" || exit 1
echo private/ >.gitignore
echo '{"feature_docs":"shared","tracker":{}}' >agent-kit.json
git add .gitignore agent-kit.json; git commit -qm "chore: setup"
git switch -qc feat/ABC-17-thing
mkdir -p private/features/ABC-17-thing src docs; echo x >private/features/ABC-17-thing/spec.md
echo a >src/app.js; git add src/app.js
git init -q -b feat/ABC-17-thing "$other"

# run COMMAND [CWD]: prints the deny reason, nothing for none.
run() {
  local in out rc
  # No pipe into the hook: switched off, it exits without reading, and the writer's broken pipe would fail the call.
  in="$(jq -nc --arg c "${2:-$repo}" --arg cmd "$1" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $c, tool_input: {command: $cmd}}')"
  out="$(bash "$hook" <<<"$in")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason' <<<"$out"
}
denies() {
  local got; got="$(run "$@")"
  [[ "$got" == "spec-guard: feature-docs: ABC-17 "*"feature-docs private ABC-17"* ]] || { echo "  want a deny for '$1', got '$got'"; fails=$((fails + 1)); }
}
silent() {
  local got; got="$(run "$@")"
  [ -z "$got" ] || { echo "  want silence for '$1', got '$got'"; fails=$((fails + 1)); }
}

denies 'git commit -m "feat: code"'
denies 'git commit'
denies "git -C $repo commit -qm x" "$tmp"
denies "cd $repo && git commit -m x" "$tmp"
denies 'bash -c "git commit -m x"'
denies 'mise exec -- git commit -m x'
silent 'git status'
silent 'git log --grep commit'
silent 'echo "git commit"'
silent 'git commit --dry-run'
silent 'gh pr view --web'
silent "git -C $other commit -m x"

git reset -q
echo n >docs/notes.md
silent 'git commit -m "feat: nothing staged"'
denies 'git add src/app.js && git commit -m x'
denies 'git add . && git commit -m x'
denies 'git add -A && git commit -m x'
denies 'cd src && git add app.js && git commit -m x'
denies 'git commit -m x src/app.js'
silent 'git add docs/notes.md && git commit -m "docs: notes"'
git add src/app.js; git commit -qm x; echo b >>src/app.js
denies 'gh pr create --fill'
denies 'glab mr create -f'
denies 'gh pr create --head feat/ABC-17-thing --base main'
silent 'git commit -m "docs: message with -a"'
denies 'git commit -am x'
denies 'git commit --all -m x'
silent 'git switch -c docs/ABC-17-first && git commit -am x'

git switch -qc feat/thing
silent 'git commit -am x'
denies 'git switch -c feat/ABC-17-late && git commit -am x'
denies 'git checkout feat/ABC-17-thing && git commit -am x'

# What the line changes before it commits: paths as typed in their folder, brace lists, and the branch it switches to.
git switch -q feat/ABC-17-thing; git reset -q --hard; mkdir -p src
denies 'echo c > src/new.js && git add src/new.js && git commit -m x'
denies 'sed -i s/a/c/ src/app.js && git add src/app.js && git commit -m x'
echo c >>src/app.js
denies 'cd src && git add app.js && cd .. && git commit -m x'
denies 'git add src/app.js && cd src && git commit -m x'
denies 'git -C src add app.js && git commit -m x'
denies 'git add src/{app,b}.js && git commit -m x'
denies 'git commit -i -m x src/app.js'
denies 'gh pr new --fill'
denies 'gh pr -R o/r create --fill'
# Docs only, whatever else is lying around or staged.
git add src/app.js
echo u >'docs/überblick.md'; echo r >README.MD
silent 'git add docs/überblick.md README.MD && git commit -m docs docs/überblick.md README.MD'
silent 'git commit -m docs docs/notes.md'
silent 'git reset -q && git add docs/notes.md && git commit -m x'
silent 'git restore --staged src && git add docs/notes.md && git commit -m x'
silent 'git reset -q -- src/app.js && git commit -m x'
denies 'git reset -q --soft HEAD && git commit -m x'
git reset -q; git add 'docs/überblick.md'
silent 'git commit -m docs'
silent 'git switch -c docs/ABC-17-x && cd docs && git commit -m x'
git reset -q --hard
git switch -q feat/thing; echo c >>src/app.js
denies 'git checkout -qb feat/ABC-17-q; git commit -am x'
denies 'git switch --create=feat/ABC-17-q; git commit -am x'
denies 'git switch -c feat/ABC-17-q && cd src && git commit -am x'
git reset -q --hard; git switch -q feat/ABC-17-thing

# An XS or S has its plan in item.md.
mkdir -p private/features/ABC-18-small
printf 'Title: small\nSize: S (owner, 2027-01-02)\n' >private/features/ABC-18-small/item.md
silent 'git switch -c feat/ABC-18-small && echo c >src/app.js && git commit -am x'
printf '## Done when\n1. It shows.\n   Proof: test | open it | it shows\n' >>private/features/ABC-18-small/item.md
git switch -qc feat/ABC-18-small; echo small >>src/app.js
reason="$(run 'git commit -am x')"
[[ "$reason" == *"ABC-18-small/item.md"*"feature-docs stage ABC-18"* ]] || { echo "  want a deny that names item.md, got '$reason'"; fails=$((fails + 1)); }
git reset -q --hard

# The T3 Code tool that pushes and opens a request by itself.
git switch -q feat/ABC-17-thing
got="$(jq -nc --arg c "$repo" '{tool_name: "mcp__t3-code__pull_request_create", cwd: $c, tool_input: {title: "t", body: "b"}}' | bash "$hook" | jq -r '.hookSpecificOutput.permissionDecision')"
[ "$got" = deny ] || { echo "  want a deny for pull_request_create, got '$got'"; fails=$((fails + 1)); }

[ -z "$(AGENT_KIT_SPEC_GUARD=off run 'git commit -am x')" ] || { echo "  AGENT_KIT_SPEC_GUARD=off did not silence it"; fails=$((fails + 1)); }
[ -z "$(bash "$hook" <<<"$RAW_JSON_ARRAY")" ] || { echo "  a payload that is no object"; fails=$((fails + 1)); }

# The note at session start.
note() { jq -nc --arg c "$repo" '{hook_event_name: "SessionStart", cwd: $c}' | bash "$hook" session; }
[ -z "$(note)" ] || { echo "  a note in a shared project"; fails=$((fails + 1)); }
echo '{"tracker":{}}' >agent-kit.json; git commit -qm "chore: no key" agent-kit.json
got="$(note | jq -r '.systemMessage')"
[[ "$got" == *'"feature_docs": "shared"'*'"feature_docs": "private"'* ]] || { echo "  want the note, got '$got'"; fails=$((fails + 1)); }
silent 'git commit -am x'
for settings in '{"tracker":{},"feature_docs":"private"}' '{}'; do
  echo "$settings" >agent-kit.json; git commit -qm "chore: setting" agent-kit.json
  [ -z "$(note)" ] || { echo "  a note for $settings"; fails=$((fails + 1)); }
done
echo '{"tracker":{}}' >agent-kit.json; git rm -q --cached agent-kit.json; git commit -qm "chore: private layout"
[ -z "$(note)" ] || { echo "  a note for an adapter that is not committed"; fails=$((fails + 1)); }

if [ "$fails" = 0 ]; then echo "spec-guard: all tests pass"; else echo "spec-guard: $fails failed"; fi
exit "$fails"
