#!/usr/bin/env bash
# The three project scripts a pipeline calls, kit/templates/project/{pipeline,deploy,smoke}.sh. A scaffolded project holds
# them as scripts/<name>.sh; the tests copy them there and run them with `bash scripts/<name>.sh ...` from the project's root, a
# git repository whose agent-kit.json is found the way land.sh finds it (the git toplevel's agent-kit.json).
#
# pipeline.sh STEP   STEP is check, deploy-dev, smoke-dev, main-checks, deploy-prod or smoke-prod. It runs, with sh -c, the command
#   of the matching agent-kit.json key: check -> `check`, deploy-dev -> `environments.dev.deploy`, smoke-dev -> `smoke`,
#   main-checks -> each command of the list `main_checks` in order (default: the one command `check`; the first failure stops the
#   list), deploy-prod -> `environments.prod.deploy`, smoke-prod -> `smoke_prod`. The command's exit code is the step's. An
#   unknown or missing STEP exits 2. A key that still holds the kit template's placeholder (its text ends in `exit 2`) makes the
#   step exit 2 with the key's name on stderr, and the placeholder is not run.
# deploy.sh ENV   ENV is dev or prod (else exit 2). Docker Compose, the house hosting target. For prod: first the command of
#   `environments.prod.dump` when it is set (it must succeed or the deploy stops), then the command of `migrate` (top-level key,
#   a command string) when it is set (it must succeed too), then `docker compose -p <name>-<env> -f compose.yaml up -d --build`
#   (-p may be --project-name). For dev: no dump. <name> is `name` in agent-kit.json, else the project folder's name. No
#   compose.yaml in the project root: exit 1 with a message on stderr, docker is not called.
# smoke.sh ENV    ENV is dev or prod (else exit 2). `curl -fsS --max-time <seconds> <address>/health`, the address from
#   `environments.<ENV>.address`. A failing curl, or no address: non-zero, and with no address curl is not called.
# `docker` and `curl` are stubs first on PATH that append their arguments to $STUB_LOG.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly EXIT_PASSTHROUGH=7
readonly EXIT_STEP_FAILED=3
readonly EXIT_CURL=22
readonly DEV_ADDRESS="http://localhost:8080"
readonly PROD_ADDRESS="https://app.example.test"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tpl="$src/kit/templates/project"
for f in pipeline deploy smoke; do [ -f "$tpl/$f.sh" ] || { echo "  $tpl/$f.sh does not exist"; fails=$((fails+1)); }; done
[ "$fails" -eq 0 ] || exit 1

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
ak_tpl="$tpl/agent-kit.json"
bin="$tmp/bin"; mkdir -p "$bin"
cat >"$bin/docker" <<'STUB'
#!/bin/sh
{ printf 'docker'; printf ' %s' "$@"; echo; } >>"$STUB_LOG"
exit "${STUB_DOCKER_EXIT:-0}"
STUB
cat >"$bin/curl" <<'STUB'
#!/bin/sh
{ printf 'curl'; printf ' %s' "$@"; echo; } >>"$STUB_LOG"
printf '%s' "${STUB_CURL_BODY:-}"
exit "${STUB_CURL_EXIT:-0}"
STUB
chmod +x "$bin/docker" "$bin/curl"

# project NAME [JQ_FILTER]: a git repository $tmp/NAME with scripts/ and an agent-kit.json whose commands append a word to $LOG
# (the filter is applied to it); sets P and LOG
project() {
  P="$tmp/$1"; LOG="$tmp/$1.log"; : >"$LOG"
  git init -q -b main "$P"; mkdir -p "$P/scripts"
  for f in pipeline deploy smoke; do cp "$tpl/$f.sh" "$P/scripts/$f.sh"; done
  jq -n --arg l "$LOG" --arg da "$DEV_ADDRESS" --arg pa "$PROD_ADDRESS" '{
    name: "demo",
    check: ("echo check >>" + $l),
    environments: {dev: {branch: "develop", deploy: ("echo deploy-dev >>" + $l), address: $da},
                   prod: {branch: "main", deploy: ("echo deploy-prod >>" + $l), address: $pa}},
    smoke: ("echo smoke-dev >>" + $l), smoke_prod: ("echo smoke-prod >>" + $l)}' | jq "${2:-.}" >"$P/agent-kit.json"
}
# edit FILTER: change the project's agent-kit.json
edit() { jq "$1" "$P/agent-kit.json" >"$P/ak.tmp" && mv "$P/ak.tmp" "$P/agent-kit.json"; }
# run SCRIPT ARGS...: bash scripts/SCRIPT.sh ARGS in $P with the stubs; sets ERR, RC
run() {
  local s="$1"; shift
  (cd "$P" && PATH="$bin:$PATH" STUB_LOG="$LOG" STUB_CURL_EXIT="${STUB_CURL_EXIT:-0}" STUB_CURL_BODY="${STUB_CURL_BODY:-}" bash "scripts/$s.sh" "$@" >/dev/null 2>"$tmp/err"); RC=$?; ERR="$(cat "$tmp/err")"
}
logged() { tr '\n' ' ' <"$LOG" | sed 's/ *$//'; }

# --- pipeline.sh ----------------------------------------------------------------------------------------------------------------
project ps
for step in check deploy-dev smoke-dev deploy-prod smoke-prod; do
  : >"$LOG"; run pipeline "$step"
  is "pipeline.sh $step: exit" 0 "$RC"; is "pipeline.sh $step: ran its command and no other" "$step" "$(logged)"
done
: >"$LOG"; run pipeline main-checks
is "main-checks defaults to check: exit" 0 "$RC"; is "main-checks defaults to check" check "$(logged)"

project pm
edit "$(printf '.main_checks = ["echo m1 >>%s", "echo m2 >>%s"]' "$LOG" "$LOG")"
run pipeline main-checks
is "main-checks runs the list: exit" 0 "$RC"; is "main-checks runs the list in order, and not check" "m1 m2" "$(logged)"
project pf
edit "$(printf '.main_checks = ["echo m1 >>%s", "exit %s", "echo m3 >>%s"]' "$LOG" "$EXIT_PASSTHROUGH" "$LOG")"
run pipeline main-checks
is "main-checks stops at the first failure and passes its exit code" "$EXIT_PASSTHROUGH" "$RC"; is "main-checks: nothing after the failure" "m1" "$(logged)"

project pe
edit "$(printf '.check = "exit %s"' "$EXIT_PASSTHROUGH")"
run pipeline check; is "check: the exit code passes through" "$EXIT_PASSTHROUGH" "$RC"

project pu
run pipeline frobnicate; is "unknown step: exit" "$EXIT_USAGE" "$RC"; is "unknown step: nothing ran" "" "$(logged)"
run pipeline; is "no step: exit" "$EXIT_USAGE" "$RC"

# A key that still holds the template's placeholder: exit 2 naming the key.
for pair in "deploy-prod|.environments.prod.deploy|environments.prod.deploy" "deploy-dev|.environments.dev.deploy|environments.dev.deploy" \
            "smoke-dev|.smoke|smoke" "smoke-prod|.smoke_prod|smoke_prod"; do
  IFS='|' read -r step key name <<<"$pair"
  project "ph-$step"; edit "$key = $(jq "$key" "$ak_tpl")"
  run pipeline "$step"
  is "placeholder $name: exit" "$EXIT_USAGE" "$RC"
  contains "placeholder $name: stderr names the key" "$name" "$ERR"
done
# A command that ends in `exit 2` text is a placeholder: the step refuses it and does not run it.
project phc
edit "$(printf '.check = "echo check >>%s; echo set check in agent-kit.json >&2; exit %s"' "$LOG" "$EXIT_USAGE")"
run pipeline check
is "a command ending in exit 2 text is a placeholder: exit" "$EXIT_USAGE" "$RC"
is "a placeholder is not run" "" "$(logged)"

# The CI production step verifies the checked-out release against the approved base.
project release-ci
git -C "$P" -c user.name=Test -c user.email=test@example.com commit -q --allow-empty -m base
release_base="$(git -C "$P" rev-parse HEAD)"
git -C "$P" update-ref refs/remotes/origin/main "$release_base"
git -C "$P" switch -q -c unrelated
git -C "$P" -c user.name=Test -c user.email=test@example.com commit -q --allow-empty -m unrelated
unrelated="$(git -C "$P" rev-parse HEAD)"
AGENT_KIT_RELEASE_SHA="$unrelated" AGENT_KIT_RELEASE_BASE=origin/main run pipeline deploy-prod
[ "$RC" -ne 0 ] || { echo "  an unrelated release commit deployed"; fails=$((fails+1)); }
is "unrelated release never reaches deploy" "" "$(logged)"
: >"$LOG"
AGENT_KIT_RELEASE_SHA="$release_base" AGENT_KIT_RELEASE_BASE=origin/main run pipeline deploy-prod
[ "$RC" -ne 0 ] || { echo "  a different checkout deployed the approved release"; fails=$((fails+1)); }
is "a different checkout never reaches deploy" "" "$(logged)"
: >"$LOG"
git -C "$P" switch -q main
AGENT_KIT_RELEASE_SHA="$release_base" AGENT_KIT_RELEASE_BASE=origin/main run pipeline deploy-prod
is "the approved checkout on production deploys" 0 "$RC"
is "the approved release reaches deploy" deploy-prod "$(logged)"

# --- deploy.sh ----------------------------------------------------------------------------------------------------------------------
project dp
printf 'services: {}\n' >"$P/compose.yaml"
edit "$(printf '.environments.prod.dump = "echo dump >>%s" | .migrate = "echo migrate >>%s"' "$LOG" "$LOG")"
# The stub docker logs `docker compose ...`; the order of dump, migrate and compose is the order of the log's lines.
: >"$LOG"; run deploy prod
is "deploy prod: exit" 0 "$RC"
is "deploy prod: dump, then migrate, then compose" "dump migrate docker" "$(awk '{print $1}' "$LOG" | tr '\n' ' ' | sed 's/ *$//')"
contains "deploy prod: docker compose" "docker compose" "$(cat "$LOG")"
contains "deploy prod: with the compose file" "-f compose.yaml" "$(cat "$LOG")"
contains "deploy prod: up -d --build" "up -d --build" "$(cat "$LOG")"
grep -Eq 'compose .*(-p|--project-name)[ =]demo-prod( |$)' "$LOG" || { echo "  deploy prod: compose has no project name demo-prod: $(cat "$LOG")"; fails=$((fails+1)); }
: >"$LOG"; run deploy dev
is "deploy dev: exit" 0 "$RC"
lacks "deploy dev: no dump" dump "$(cat "$LOG")"
contains "deploy dev: docker compose runs" "up -d --build" "$(cat "$LOG")"
grep -Eq 'compose .*(-p|--project-name)[ =]demo-dev( |$)' "$LOG" || { echo "  deploy dev: compose has no project name demo-dev: $(cat "$LOG")"; fails=$((fails+1)); }
# A failing dump stops the deploy; so does a failing migration.
edit "$(printf '.environments.prod.dump = "echo dump >>%s; exit %s"' "$LOG" "$EXIT_STEP_FAILED")"
: >"$LOG"; run deploy prod
[ "$RC" -ne 0 ] || { echo "  deploy prod with a failing dump: exit 0"; fails=$((fails+1)); }
is "a failed dump stops the deploy before migrate and compose" "dump" "$(logged)"
edit "$(printf '.environments.prod.dump = "echo dump >>%s" | .migrate = "echo migrate >>%s; exit %s"' "$LOG" "$LOG" "$EXIT_STEP_FAILED")"
: >"$LOG"; run deploy prod
[ "$RC" -ne 0 ] || { echo "  deploy prod with a failing migration: exit 0"; fails=$((fails+1)); }
is "a failed migration stops the deploy before compose" "dump migrate" "$(logged)"
# Neither dump nor migrate set: only compose.
edit 'del(.environments.prod.dump) | del(.migrate)'
: >"$LOG"; run deploy prod
is "deploy prod with neither dump nor migrate: exit" 0 "$RC"; contains "deploy prod with neither: compose runs" "up -d --build" "$(cat "$LOG")"
# The project name falls back to the folder's name.
edit 'del(.name)'
: >"$LOG"; run deploy prod
grep -Eq 'compose .*(-p|--project-name)[ =]dp-prod( |$)' "$LOG" || { echo "  deploy: no name in agent-kit.json: the project name is not the folder's (dp-prod): $(cat "$LOG")"; fails=$((fails+1)); }
run deploy staging; is "deploy: unknown environment: exit" "$EXIT_USAGE" "$RC"
run deploy; is "deploy: no environment: exit" "$EXIT_USAGE" "$RC"
project nc
run deploy dev
is "deploy with no compose.yaml: exit" "$EXIT_FAILED" "$RC"
[ -n "$ERR" ] || { echo "  deploy with no compose.yaml: no message on stderr"; fails=$((fails+1)); }
is "deploy with no compose.yaml: docker is not called" "" "$(logged)"

# --- smoke.sh --------------------------------------------------------------------------------------------------------------------------
project sm
for pair in "dev|$DEV_ADDRESS" "prod|$PROD_ADDRESS"; do
  e="${pair%%|*}"; addr="${pair#*|}"
  : >"$LOG"; run smoke "$e"
  is "smoke $e: exit" 0 "$RC"
  contains "smoke $e: curl -fsS" "-fsS" "$(cat "$LOG")"
  contains "smoke $e: curl --max-time" "--max-time" "$(cat "$LOG")"
  contains "smoke $e: curls the address' /health" "$addr/health" "$(cat "$LOG")"
done
EXPECTED_VERSION=v2.0.0 STUB_CURL_BODY='{"status":"ok","version":"v2.0.0"}' run smoke prod
is "versioned smoke accepts the expected version" 0 "$RC"
for body in '{"status":"ok","version":"v1.9.0"}' '{"status":"ok"}' 'healthy'; do
  EXPECTED_VERSION=v2.0.0 STUB_CURL_BODY="$body" run smoke prod
  [ "$RC" -ne 0 ] || { echo "  versioned smoke accepted health response $body"; fails=$((fails+1)); }
done
: >"$LOG"; STUB_CURL_EXIT=$EXIT_CURL run smoke dev
[ "$RC" -ne 0 ] || { echo "  smoke with a failing curl: exit 0"; fails=$((fails+1)); }
project sn; edit 'del(.environments.prod.address)'
run smoke prod
[ "$RC" -ne 0 ] || { echo "  smoke with no address: exit 0"; fails=$((fails+1)); }
is "smoke with no address: curl is not called" "" "$(logged)"
run smoke staging; is "smoke: unknown environment: exit" "$EXIT_USAGE" "$RC"
exit "$fails"
