#!/usr/bin/env bash
# check_pipeline: no stage starts the project's full check on this computer, and each says what to wait for. In-between commits
# get the focused commands for the files they changed, and those cannot be the full check under another name. Also, in any
# project: two check-commit runs at once on one commit run one check, and a second `test-first --red` runs nothing.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"; unset AGENT_KIT_PROJECT
export AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl" AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
POLL=0.1; export AGENT_KIT_CHECK_LOCK_POLL="$POLL"
source "$(dirname "$0")/project.sh"
readonly RED=1 REFUSED=2 SLOW=2 TOO_LONG=30
bin="$src/kit/bin"
# at LABEL EXIT TEXT COMMAND...: run in the project; TEXT must be in its output and no full check may have started
at() {
  local label="$1" want="$2" text="$3" rc=0; shift; shift; shift
  out="$(cd "$P" && "$@" 2>&1)" || rc=$?
  check "$label" "$want" "$rc"; [ -z "$text" ] || contains "$label" "$text" "$out"
  none_ran "$label"
}

# --- check-commit ------------------------------------------------------------------------------------------------------------------
project; put web/b.txt b; save "feat: web"; sha="$(head_of)"
gitlab "$sha" running check-code=running; at "check-commit: running" "$REFUSED" "$PIPELINE_URL/$REQUEST_PIPELINE" "$bin/checks/check-commit" "$sha"
check "check-commit says it in one line" 1 "$(wc -l <<<"$out" | tr -d ' ')"
gitlab "$sha" failed check-code=failed; at "check-commit: red" "$RED" "nothing runs here" "$bin/checks/check-commit" "$sha"
gitlab "$sha" success check-code=success check-web=success; at "check-commit: green" 0 "passed" "$bin/checks/check-commit" "$sha"
: >"$FAKE/down"; at "check-commit: no answer" "$REFUSED" "would not count" "$bin/checks/check-commit" "$sha"; rm "$FAKE/down"
at "check-commit: the lock switched off" 0 "" env AGENT_KIT_CHECK_LOCK=off "$bin/checks/check-commit" "$sha"
adapter 'del(.check_pipeline)' >"$P/agent-kit.json"; save "chore: drop it"; gitlab "$(head_of)" success
at "check-commit: the setting dropped on the branch" "$REFUSED" "" "$bin/checks/check-commit" HEAD
adapter 'del(.check_pipeline)' >"$tmp/other.json"
at "check-commit: another adapter in the environment" "$REFUSED" "" env AGENT_KIT_PROJECT="$tmp/other.json" "$bin/checks/check-commit" HEAD

# --- catch-up ----------------------------------------------------------------------------------------------------------------------
project; put web/b.txt b; save "feat: web"; git -C "$P" branch -q -f develop origin/develop
git -C "$P" checkout -q develop; put docs/c.md c; save "docs: c"; git -C "$P" checkout -q fix/1-x
gitlab "$(head_of)" running check-code=running
at "catch-up --no-land merges and runs nothing" 0 "the pipeline of its request checks it" "$bin/landing/catch-up" develop --no-land
before="$(git -C "$P" rev-parse develop)"
at "catch-up that lands needs the pipeline of the merge" "$RED" "nothing landed" "$bin/landing/catch-up" develop --land ff
for option in --no-check "--check true"; do
  # shellcheck disable=SC2086  # an option and its value
  at "catch-up $option does not replace the pipeline" "$RED" "nothing landed" "$bin/landing/catch-up" develop --land ff $option
done
check "nothing landed" "$before" "$(git -C "$P" rev-parse develop)"
for c in "sh scripts/check.sh" "cd web && sh scripts/part.sh" "make all" "bash -c 'sh scripts/check.sh'"; do
  at "catch-up --check is the full check: $c" "$RED" "full check" "$bin/landing/catch-up" develop --no-land --check "$c"
done
at "catch-up --check with another command goes on" 0 "" "$bin/landing/catch-up" develop --no-land --check "true"

put .gitlab-ci.yml "jobs: fake"; save "ci: edit"; gitlab "$(head_of)" success check-code=success check-web=success
at "a landing names the edited pipeline" 0 "edits the pipeline that checks it (.gitlab-ci.yml)" env -u CLAUDECODE "$bin/landing/catch-up" develop --land ff
check "it landed" "$(head_of)" "$(git -C "$P" rev-parse develop)"

# --- test-first and check-changed ------------------------------------------------------------------------------------------------------
tests_commit() { put web/b.test.sh "[ -e b.txt ]"; git -C "$P" add -A; git -C "$P" commit -q -m "test: b" -m "Stage: test"; }
project; tests_commit; : >"$SOME"
at "test-first --red runs the changed test" 0 "is red; recorded" "$bin/gates/test-first" --red --base origin/develop
check "only the changed test ran" "some b.test.sh" "$(cat "$SOME")"
at "a second --red runs nothing" 0 "recorded before" "$bin/gates/test-first" --red --base origin/develop
check "the test ran once" "some b.test.sh" "$(cat "$SOME")"
put web/b.txt b; save "feat: b"
at "test-first wants the focused pass" "$REFUSED" "check-changed" "$bin/gates/test-first" --base origin/develop
at "check-changed passes" 0 "passed its focused commands" "$bin/checks/check-changed" HEAD --base origin/develop
contains "check-changed names what it did not cover" "web/b.txt" "$out"
at "test-first takes it" 0 "went test first" "$bin/gates/test-first" --base origin/develop
: >"$SOME"; at "check-changed again runs nothing" 0 "before" "$bin/checks/check-changed" HEAD --base origin/develop; check "nothing ran again" "" "$(cat "$SOME")"
(cd "$P" && source "$bin/lib.sh" && check_pass_valid HEAD); check "a focused pass is no pass of the check" 1 "$?"
put web/b.test.sh false; save "test: broken"; at "check-changed: a failing test" "$RED" "failed" "$bin/checks/check-changed" HEAD --base origin/develop
project; put docs/a.md b; save "docs: b"; at "a change no command covers" 0 "the pipeline of the request checks it" "$bin/checks/check-changed" HEAD --base origin/develop
project '.check_pipeline.focused = []'; tests_commit; at "--red with nothing to run proves nothing" "$REFUSED" "covers" "$bin/gates/test-first" --red --base origin/develop
project '.static_checks = "cd web; sh scripts/part.sh"'; tests_commit; at "static_checks that is the full check" "$REFUSED" "full check" "$bin/gates/test-first" --red --base origin/develop
project '.check_pipeline.focused[0].run = "touch left.txt; sh ../scripts/some.sh {files}"'; put web/b.test.sh true; git -C "$P" add -A; git -C "$P" commit -q -m "test: b" -m "Stage: test"
at "--red: passing tests that leave a file are not red" "$REFUSED" "proved nothing" "$bin/gates/test-first" --red --base origin/develop
narrow() {   # narrow LABEL RUN TEXT: a focused command that is not narrow is refused
  project ".check_pipeline.focused[0] = {paths: [\"web/**\"], run: \"$2\"}"; tests_commit
  at "$1" "$REFUSED" "$3" "$bin/checks/check-changed" HEAD --base origin/develop
}
narrow "a command without the files" "sh scripts/some.sh" "takes no {files}"
narrow "the files glued to a word" "sh scripts/some.sh x{files}" "takes no {files}"
project '.check = "runner" | .check_pipeline.focused[0].run = "runner {files}"'; printf '#!/bin/sh\nfor f in "$@"; do sh "$f" || exit 1; done\n' >"$tmp/fakebin/runner"; chmod +x "$tmp/fakebin/runner"
put 'web/a&b.test.sh' true; put "web/it's.test.sh" true; save "test: names"; at "the check's own runner on the changed files, with odd names" 0 "passed its focused commands" "$bin/checks/check-changed" HEAD --base origin/develop
project '.check = "pytest" | .check_pipeline.focused[0] = {paths: ["**/*.test.sh"], run: "pytest {dirs}"}'; cp "$tmp/fakebin/runner" "$tmp/fakebin/pytest"
put top.test.sh true; save "test: top"; at "the folder of all tests is no narrow run" "$REFUSED" "runs the full check" "$bin/checks/check-changed" HEAD --base origin/develop
narrow "the check with the files behind it" "sh scripts/check.sh {files}" "runs the full check"
narrow "the check in front of the files" "sh scripts/check.sh && echo {files}" "runs the full check"
narrow "a local name of the check" "make all # {files}" "runs the full check"
project '.check_pipeline.focused[0] = {paths: ["web/**/*.test.sh"], run: "sleep '"$TOO_LONG"'; echo {files}"}'; tests_commit
at "a wide run is stopped" "$REFUSED" "stopped after" env AGENT_KIT_FOCUSED_LIMIT=1 AGENT_KIT_CHECK_LOCK_STOP_GRACE=1 "$bin/checks/check-changed" HEAD --base origin/develop

# --- open-request, playtest-verdict ------------------------------------------------------------------------------------------------------
project '.code_host.open_item = "cat >/dev/null; echo none"'; put web/b.txt b; save "feat: web"
printf 'feat: web\n\nText.\n' >"$tmp/text"
at "open-request runs no check" 0 "the pipeline of this request is the check" bash -c "'$bin/host/open-request' --item 1 <'$tmp/text'"
item="$tmp/item"; mkdir -p "$item/proof"; echo saved >"$item/proof/1.txt"
printf 'Title: x\nSize: S (owner, 2026-12-01)\n\n## Done when\n1. It runs.\n   Proof: run | true | exit 0\n## Must not break\nnone (new)\n' >"$item/item.md"
verdict_file() {   # verdict_file OWNER-LINE
  printf '# Playtest\n\n## Proof\n- 1 | pass | run | %s | proof/1.txt | ok\nOpen findings: none\n\n## Only you can check\n%s\n\nHead: %s\nVerdict: ready\n' "$(head_of)" "$1" "$(head_of)" >"$item/playtest.md"
}
verdict() { at "$1" "$2" "$3" "$bin/gates/playtest-verdict" --rev HEAD --base origin/develop "$item/playtest.md"; }
verdict_file none; sha="$(head_of)"
gitlab "$sha" running check-code=running; verdict "verdict: running" 1 "not finished"
gitlab "$sha" success check-code=success; verdict "verdict: a needed job is missing" 1 "check-web"
gitlab "$sha" success check-code=success check-web=success; verdict "verdict: green" 0 ""
put .gitlab-ci.yml "jobs: fake"; save "ci: edit"; verdict_file none
gitlab "$(head_of)" success check-code=success check-web=success; verdict "verdict: the pipeline is edited and the owner is not told" 1 "edits .gitlab-ci.yml"
verdict_file "- The pipeline that checks this is edited in .gitlab-ci.yml | person | read it | read that part of the diff"; verdict "verdict: the owner is told" 0 ""

# --- a project without the setting works as before, and one commit costs one check ---------------------------------------------------------
project 'del(.check_pipeline) | .check = "echo full >>\"$RAN\"; sleep 1"'
(cd "$P" && "$bin/checks/check-commit" HEAD >"$tmp/one" 2>&1) & one=$!
(cd "$P" && "$bin/checks/check-commit" HEAD >"$tmp/two" 2>&1) & two=$!
wait "$one"; check "first of two at once" 0 "$?"; wait "$two"; check "second of two at once" 0 "$?"
check "two check-commit at once run one check" 1 "$(full_runs)"
project 'del(.check_pipeline) | .check = "echo full >>\"$RAN\"; sleep '"$SLOW"'; false"'
(cd "$P" && "$bin/checks/check-commit" HEAD >"$tmp/one" 2>&1) & one=$!
(cd "$P" && "$bin/checks/check-commit" HEAD >"$tmp/two" 2>&1) & two=$!
wait "$one"; check "first of two red at once" 1 "$?"; wait "$two"; check "second of two red at once" 1 "$?"
check "two red at once run one check" 1 "$(full_runs)"
(cd "$P" && "$bin/checks/check-commit" HEAD >/dev/null 2>&1); check "a later run of a red check runs again" "$SLOW" "$(full_runs)"
project 'del(.check_pipeline) | .check = "echo full >>\"$RAN\"; false"'; tests_commit
for n in first second; do (cd "$P" && "$bin/gates/test-first" --red --base origin/develop >/dev/null 2>&1); check "--red, run $n" 0 "$?"; done
check "two --red on one commit run one check" 1 "$(full_runs)"
[ "$fails" -eq 0 ] && echo "no-local-run: all tests pass"
exit "$fails"
