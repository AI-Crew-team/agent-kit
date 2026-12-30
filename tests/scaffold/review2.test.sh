#!/usr/bin/env bash
# Eight rules for what the scaffold skill writes and says, one section each.
#
# Interface these tests fix (the builder implements exactly this):
#   1. The check job of the written pipeline installs dependencies before `scripts/pipeline.sh check`: `pnpm install
#      --frozen-lockfile` when package_manager is pnpm, `go mod download` when needs lists go, nothing when the project has
#      neither. The GitHub checkout of the check job has `fetch-depth: 0`. check-tests.sh, run in CI (CI=true) with the
#      adapter's dev branch missing on origin, falls back to a usable base (not exit 2); outside CI it still exits 2.
#   2. release SKILL.md step 8 and stages.md compare the pipeline's sha with the merge (or tag) commit and wait while the answer is
#      none or another sha, and wait for the tag's pipeline (production deploy and smoke) before the release is done.
#   3. Adapt mode, own-machine: the pipeline file uses the project's dev_branch, not `develop`. The optional adapt answer
#      `tag_format` follows the new-mode rule (own-machine accepts only semver: exit 2 naming semver otherwise); with no
#      `tag_format` the pipeline's tag filter matches the default tag format of /release (release-YYYY-MM-DD.N).
#   4. SKILL.md has a hosting step: the word hosting, own machine as the default, the answers fields dev_address, prod_address.
#   5. A flat project takes the optional answers field `lint`; agent-kit.json check runs it before the stack's tests.
#   6. (the audit.sh part is in tests/scaffold/audit.test.sh)
#   7. posthog.ts enables exception capture. The answers field `analytics_features` (list of strings from replay, flags, surveys,
#      experiments; analytics on only; anything else exit 2 naming the field) sets the PostHog init config: a feature that is
#      not chosen is disabled (disable_session_recording, disable_surveys, advanced_disable_feature_flags true), a chosen one is
#      not disabled; experiments needs flags, so it keeps flags enabled. analytics.md and SKILL.md name the question.
#   8. kit/docs/digests/README.md has a `## Waiting` section that lists a Design pattern names digest; the owner's reminder bullet in
#      brain/index.md names every waiting area. (The brain/ part is red until the owner's own commit adds the words.)
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly EXIT_FOUND=1
readonly PREVIEW_BYTES=300
readonly PREVIEW_PORT=4173
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
readonly SKILL_MAX_LINES=100
readonly GO_VERSION="1.22"
readonly SHORT_SHA_MIN=7
readonly RELEASE_STEP_NO=8
readonly OWN_DEV_BRANCH="dev"
readonly ORIGIN_NAME="origin"
readonly FEATURES="replay flags surveys experiments"
readonly OPT_REPLAY="disable_session_recording"
readonly OPT_SURVEYS="disable_surveys"
readonly OPT_FLAGS="advanced_disable_feature_flags"
readonly OPT_EXCEPTIONS_ON="capture_exceptions: true"
readonly WAITING_HEADING="## Waiting"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER CI
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sk="$src/kit/skills/scaffold"
sc="$sk/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

stub="$tmp/stub"; mkdir -p "$stub"
for t in pnpm npm npx; do cp "$FIX/fake-pm.sh" "$stub/$t"; chmod +x "$stub/$t"; done
printf '#!/bin/sh\nexit 0\n' >"$stub/go"; chmod +x "$stub/go"
export PATH="$stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$PREVIEW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }
# before LABEL FILE_TEXT FIRST SECOND: the line of FIRST comes before the line of SECOND (both must exist)
before() {
  local a b
  a="$(grep -nF -- "$3" <<<"$2" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$4" <<<"$2" | head -1 | cut -d: -f1)"
  { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || bad "$1: '$3' is not before '$4'"
}

# sc CASE ARGS...: the script run from a neutral folder; sets out (stdout and stderr) and rc
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# mk CASE [JQ_FILTER]: a web answers file on the fixture stack (file tracker, code host git, no hosting answer)
mk() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' | jq --arg fix "$FIX" "${2:-.}" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
# go CASE: the two calls of a new project; sets r1 r2 o2
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc
}
k() { jq -r "$1" "$P/agent-kit.json" 2>&1; }
OWN='.hosting = "own-machine" | .dev_address = "'"$DEV_URL"'" | .prod_address = "'"$PROD_URL"'" | .tag_format = "semver"'
# job FILE KIND: the check job of a pipeline file (github: two-space key under jobs; gitlab: top-level key)
job() {
  case "$2" in
    github) awk '/^  check:/{f=1;next} f&&/^  [a-z0-9-]+:/{f=0} f' "$1" ;;
    gitlab) awk '/^check:/{f=1;next} f&&/^[a-z]/{f=0} f' "$1" ;;
  esac
}

# a Go project: no package.json beside go.mod, so the answers' profile is the only one
printf '#!/bin/sh\nsh %s/gen.sh\nrm -f package.json\nprintf "module demo-app\\n\\ngo %s\\n" >go.mod\n' "$FIX" "$GO_VERSION" >"$tmp/gogen.sh"

# --- 1. the pipeline installs dependencies and fetches the history -------------------------------------------------------------------
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" ;; gitlab) pf=".gitlab-ci.yml" ;; esac
  mk "pl-pnpm-$host" ".package_manager = \"pnpm\" | .code_host = \"$host\" | $OWN"; go "pl-pnpm-$host"
  is "pipeline pnpm/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  [ -n "$body" ] || bad "pipeline pnpm/$host: no check job found in $pf"
  contains "pipeline pnpm/$host: the check job installs from the lockfile" "pnpm install --frozen-lockfile" "$body"
  before "pipeline pnpm/$host: install before the check" "$body" "pnpm install --frozen-lockfile" "scripts/pipeline.sh check"
  if [ "$host" = github ]; then contains "pipeline pnpm/github: the check job checks out the full history" "fetch-depth: 0" "$body"; fi

  mk "pl-go-$host" ".platform = \"server\" | .needs = [\"sh\", \"go\"] | .generator = \"sh $tmp/gogen.sh\" | .profile = \"go-server\" | .code_host = \"$host\" | $OWN"; go "pl-go-$host"
  is "pipeline go/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  contains "pipeline go/$host: the check job downloads the Go modules" "go mod download" "$body"
  before "pipeline go/$host: download before the check" "$body" "go mod download" "scripts/pipeline.sh check"
  lacks "pipeline go/$host: no pnpm step for a Go project" "pnpm" "$body"

  mk "pl-none-$host" ".code_host = \"$host\" | $OWN"; go "pl-none-$host"
  is "pipeline none/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  lacks "pipeline none/$host: no install step without dependencies" "install" "$body"
  lacks "pipeline none/$host: no module download without Go" "mod download" "$body"
done

# check-tests.sh in CI, with origin but no origin/<dev branch>: a usable base instead of exit 2
ct="$tmp/ct"; mkdir -p "$ct/up" "$ct/work"
git -C "$ct/up" init -q --bare -b main
git -C "$ct/work" init -q -b main; git -C "$ct/work" remote add "$ORIGIN_NAME" "$ct/up"
printf '{"test_paths": ["test/**"], "environments": {"dev": {"branch": "develop"}}}\n' >"$ct/work/agent-kit.json"
printf 'one\n' >"$ct/work/app.txt"; git -C "$ct/work" add -A; git -C "$ct/work" commit -q -m "feat: first"
git -C "$ct/work" push -q "$ORIGIN_NAME" main
printf 'two\n' >>"$ct/work/app.txt"; git -C "$ct/work" commit -q -am "feat: second"
no_ "check-tests setup: origin/develop does not exist" git -C "$ct/work" rev-parse -q --verify "refs/remotes/$ORIGIN_NAME/develop"
ctr() { out="$(cd "$ct/work" && env "$@" bash "$tpl/check-tests.sh" 2>&1)"; rc=$?; }
ctr -u CI
is "check-tests outside CI, no origin/develop: still a setup error" "$EXIT_USAGE" "$rc"
ctr CI=true
is "check-tests in CI, no origin/develop, clean history: exit" 0 "$rc"
mkdir -p "$ct/work/test"; printf 'x\n' >"$ct/work/test/a.test.sh"; git -C "$ct/work" add -A; git -C "$ct/work" commit -q -m "feat: a test with no trailer"
ctr CI=true
is "check-tests in CI, no origin/develop, bad commit: it is found (exit 1, not 2)" "$EXIT_FOUND" "$rc"
matches "check-tests in CI names the offending commit" "^[0-9a-f]{$SHORT_SHA_MIN,} " "$out"

# --- 2. /release waits for the right pipeline ---------------------------------------------------------------------------------------------
step8="$(grep -E "^$RELEASE_STEP_NO\. \*\*Tag and production" "$src/kit/skills/release/SKILL.md")"
[ -n "$step8" ] || bad "release SKILL.md: step 8 not found"
matches "release step 8: compares the pipeline's sha with the merge commit" 'sha.*merge commit|merge commit.*sha' "$step8"
matches "release step 8: waits while the answer is none or another sha" '(different|another|other) sha' "$step8"
matches "release step 8: the tag's pipeline is compared with the tag commit" 'tag.*sha|sha.*tag' "$step8"
matches "release step 8: waits for the tag's pipeline (deploy and smoke) before done" 'tag.*pipeline.*(deploy|smoke)|production deploy.*smoke' "$step8"
st8="$(grep -E "^$RELEASE_STEP_NO\. After the merge, wait for the main pipeline" "$src/kit/docs/stages.md")"
[ -n "$st8" ] || bad "stages.md: the Stage 4 step that waits for the main pipeline is not found"
matches "stages.md: compares the pipeline's sha with the merge commit" 'sha' "$st8"
matches "stages.md: waits while the answer is none or another sha" '(different|another|other) sha|sha.*(differs|different)' "$st8"

# --- 3. adapt mode, own-machine: the dev branch and the tag format --------------------------------------------------------------------
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$sk" "$fk/skills/scaffold"
printf '#!/bin/sh\necho "doctor: stub"\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"
arepo() {   # arepo CASE: a repository with main and the branch $OWN_DEV_BRANCH
  local p="$tmp/ws/$1/proj"; mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"; printf '# Rules\n\nUse tabs.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md"
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch "$OWN_DEV_BRANCH"
}
aans() {   # aans CASE HOST [FILTER]: adapt answers, committed layout, own-machine, dev_branch $OWN_DEV_BRANCH
  jq -n --arg t "$tmp/ws/$1/proj" --arg host "$2" --arg port "$PREVIEW_PORT" --arg da "$DEV_URL" --arg pa "$PROD_URL" --arg db "$OWN_DEV_BRANCH" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: $host,
    dev_branch: $db, prod_branch: "main", dev_deploy: "", prod_deploy: "",
    check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "", smoke_prod: "", e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: [], hosting: "own-machine", dev_address: $da, prod_address: $pa
  }' | jq "${3:-.}" >"$tmp/in/$1.json"
  AA="$tmp/in/$1.json"
}
ktree() { rm -rf "${tmp:?}/k-$1"; mkdir -p "$tmp/k-$1"; git -C "$tmp/ws/$1/proj" archive kit-setup | tar -x -C "$tmp/k-$1"; KT="$tmp/k-$1"; }
nocomment() { grep -v '^[[:space:]]*#' "$1"; }
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" ;; gitlab) pf=".gitlab-ci.yml" ;; esac
  arepo "ad-dev-$host"; aans "ad-dev-$host" "$host"
  SC="$fksc" sc "ad-dev-$host" --answers "$AA" --yes; unset SC
  is "adapt $host dev_branch $OWN_DEV_BRANCH: exit" 0 "$rc"
  ktree "ad-dev-$host"
  body="$(nocomment "$KT/$pf" 2>/dev/null)"
  [ -n "$body" ] || bad "adapt $host: $pf was not written"
  lacks "adapt $host: the pipeline does not hard-code develop" "develop" "$body"
  if [ "$host" = github ]; then contains "adapt github: pushes on the dev branch" "branches: [$OWN_DEV_BRANCH, main]" "$body"
  else contains "adapt gitlab: jobs run on the dev branch" "== \"$OWN_DEV_BRANCH\"" "$body"; fi
  # no tag_format in the answers: the tag filter matches the default format of /release
  matches "adapt $host with no tag_format: the tag filter matches release-YYYY-MM-DD.N" 'release-' "$body"
done
# dev and prod branches of the project's own, with the default tag filter: the branch and tag lines, to the character
readonly OWN_DEV=integration OWN_PROD=stable
readonly BRANCH_AND_TAG_LINE='branches:|tags: \[.release|github\.ref == |CI_COMMIT_BRANCH|CI_COMMIT_TAG =~|AGENT_KIT_RELEASE_BASE'
lines_github="$(cat <<'LINES'
branches: [integration, stable]
tags: ['release-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].[0-9]*']
if: github.event_name == 'pull_request' || github.ref == 'refs/heads/integration'
if: github.event_name == 'push' && github.ref_protected && github.ref == 'refs/heads/integration'
if: github.event_name == 'push' && github.ref_protected && github.ref == 'refs/heads/integration'
if: github.ref == 'refs/heads/stable'
AGENT_KIT_RELEASE_BASE: origin/stable
AGENT_KIT_RELEASE_BASE: origin/stable
LINES
)"
lines_gitlab="$(cat <<'LINES'
- if: '$CI_COMMIT_BRANCH == "integration"'
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_BRANCH == "integration"'
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_BRANCH == "integration"'
- if: '$CI_COMMIT_BRANCH == "stable"'
AGENT_KIT_RELEASE_BASE: origin/stable
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_TAG =~ /^release-\d{4}-\d{2}-\d{2}\.\d+$/'
AGENT_KIT_RELEASE_BASE: origin/stable
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_TAG =~ /^release-\d{4}-\d{2}-\d{2}\.\d+$/'
LINES
)"
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" want="$lines_github" ;; gitlab) pf=".gitlab-ci.yml" want="$lines_gitlab" ;; esac
  arepo "ad-own-$host"; git -C "$tmp/ws/ad-own-$host/proj" branch "$OWN_PROD"; git -C "$tmp/ws/ad-own-$host/proj" branch "$OWN_DEV"
  aans "ad-own-$host" "$host" ".dev_branch = \"$OWN_DEV\" | .prod_branch = \"$OWN_PROD\""
  SC="$fksc" sc "ad-own-$host" --answers "$AA" --yes; unset SC
  is "adapt $host, branches of its own: exit" 0 "$rc"
  ktree "ad-own-$host"
  is "adapt $host, branches of its own: the branch and tag lines" "$want" \
    "$(nocomment "$KT/$pf" 2>/dev/null | grep -E -- "$BRANCH_AND_TAG_LINE" | sed 's/^[[:space:]]*//')"
done
arepo ad-tag-def; aans ad-tag-def github '.tag_format = "default"'
SC="$fksc" sc ad-tag-def --answers "$AA" --yes; unset SC
is "adapt own-machine with tag_format default: refused" "$EXIT_USAGE" "$rc"
matches "adapt own-machine with tag_format default: names semver" 'semver' "$out"
arepo ad-tag-own; aans ad-tag-own github '.tag_format = "own" | .tag_format_text = "v-{date}"'
SC="$fksc" sc ad-tag-own --answers "$AA" --yes; unset SC
is "adapt own-machine with an own tag_format: refused" "$EXIT_USAGE" "$rc"
arepo ad-tag-sem; aans ad-tag-sem github '.tag_format = "semver"'
SC="$fksc" sc ad-tag-sem --answers "$AA" --yes; unset SC
is "adapt own-machine with tag_format semver: exit" 0 "$rc"
ktree ad-tag-sem
body="$(nocomment "$KT/.github/workflows/pipeline.yml" 2>/dev/null)"
matches "adapt semver: the tag filter is the vX.Y.Z one" "tags: \['v" "$body"
lacks "adapt semver: no default-format tag filter" "release-" "$body"

# --- 4. SKILL.md asks the hosting question ------------------------------------------------------------------------------------------------
skill="$sk/SKILL.md"
sk_hosting="$(grep -i 'hosting' "$skill" || true)"
[ -n "$sk_hosting" ] || bad "SKILL.md has no step that asks about hosting"
matches "SKILL.md hosting step: own machine is the default" '(own machine|own-machine).*(default|recommend)|(default|recommend).*(own machine|own-machine)' "$sk_hosting"
matches "SKILL.md hosting step: the answers field dev_address" 'dev_address' "$(cat "$skill")"
matches "SKILL.md hosting step: the answers field prod_address" 'prod_address' "$(cat "$skill")"
matches "SKILL.md hosting step: the answers field hosting" '`hosting`' "$(cat "$skill")"
is "SKILL.md stays within $SKILL_MAX_LINES lines" "ok" "$([ "$(wc -l <"$skill" | tr -d ' ')" -le "$SKILL_MAX_LINES" ] && echo ok || echo long)"

# --- 5. a flat project's check holds the stack's lint --------------------------------------------------------------------------------------
LINT_MARK="lint-ran-here"
mk flat-lint ".lint = \"echo $LINT_MARK\""; go flat-lint
is "flat project with lint: both calls succeed" "0 0" "$r1 $r2"
chk="$(k .check)"
contains "flat project: the check runs the lint command" "$LINT_MARK" "$chk"
before "flat project: the lint runs before the tests" "$chk" "$LINT_MARK" "check.sh"
mk flat-nolint; go flat-nolint
lacks "flat project with no lint answer: the check holds no lint" "$LINT_MARK" "$(k .check)"

# --- 7. exception capture and analytics features ---------------------------------------------------------------------------------------------
# posthog-js docs (context7, /posthog/posthog-js, config reference): the init option is `capture_exceptions` (boolean or object),
# unset means the project setting applies. Other option names: disable_session_recording, disable_surveys, advanced_disable_feature_flags.
contains "posthog.ts template enables exception capture" "$OPT_EXCEPTIONS_ON" "$(cat "$src/kit/templates/analytics/web/src/analytics/posthog.ts")"
matches "analytics.md names the features question" 'analytics_features' "$(cat "$sk/references/analytics.md")"
for f in $FEATURES; do matches "analytics.md names $f" "$f" "$(cat "$sk/references/analytics.md")"; done
matches "analytics.md: the non-technical track gets the features off by default" 'non-technical.*(default|off)|(default|off).*non-technical' "$(cat "$sk/references/analytics.md")"
matches "SKILL.md names the answers field analytics_features" 'analytics_features' "$(cat "$skill")"
cat >"$tmp/vuegen.sh" <<'GEN'
#!/bin/sh
mkdir -p src test public
printf '{"name":"demo-app","version":"0.0.0","private":true,"type":"module","scripts":{"test":"vitest run"},"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf "import { createApp } from 'vue'\n\nimport App from './App.vue'\n\nconst app = createApp(App)\n\napp.mount('#app')\n" >src/main.ts
printf '<script setup lang="ts"></script>\n\n<template>\n  <h1>You did it!</h1>\n</template>\n' >src/App.vue
printf '<!doctype html>\n<html><body><div id="app"></div></body></html>\n' >index.html
echo 'exit 0' >test/app.test.sh
GEN
amk() { mk "$1" ".generator = \"sh $tmp/vuegen.sh\" | .analytics = \"on\" | ${2:-.}"; }
amk feat-none; go feat-none
is "analytics on, no features: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
contains "analytics on: exception capture is on in the project's init" "$OPT_EXCEPTIONS_ON" "$ph"
for o in $OPT_REPLAY $OPT_SURVEYS $OPT_FLAGS; do contains "no features chosen: $o is disabled" "$o: true" "$ph"; done
amk feat-replay '.analytics_features = ["replay"]'; go feat-replay
is "analytics_features replay: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
lacks "replay chosen: session recording is not disabled" "$OPT_REPLAY: true" "$ph"
contains "replay chosen: surveys stay disabled" "$OPT_SURVEYS: true" "$ph"
contains "replay chosen: flags stay disabled" "$OPT_FLAGS: true" "$ph"
amk feat-exp '.analytics_features = ["experiments", "surveys"]'; go feat-exp
is "analytics_features experiments, surveys: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
lacks "experiments chosen: flags are not disabled (experiments need them)" "$OPT_FLAGS: true" "$ph"
lacks "surveys chosen: surveys are not disabled" "$OPT_SURVEYS: true" "$ph"
contains "experiments and surveys chosen: replay stays disabled" "$OPT_REPLAY: true" "$ph"
amk feat-bad '.analytics_features = ["telepathy"]'; sc feat-bad --answers "$A"
is "an unknown feature: exit" "$EXIT_USAGE" "$rc"; contains "an unknown feature names the field" "analytics_features" "$out"
mk feat-off '.analytics = "off" | .analytics_features = ["replay"]'; sc feat-off --answers "$A"
is "analytics_features with analytics off: exit" "$EXIT_USAGE" "$rc"; contains "features with analytics off names the field" "analytics_features" "$out"
amk feat-text '.analytics_features = "replay"'; sc feat-text --answers "$A"
is "analytics_features that is not a list: exit" "$EXIT_USAGE" "$rc"

# --- 8. the waiting digests -----------------------------------------------------------------------------------------------------------------
readme="$src/kit/docs/digests/README.md"
waiting="$(awk -v h="$WAITING_HEADING" '$0 == h {f=1; next} /^## / {f=0} f' "$readme")"
[ -n "$waiting" ] || bad "digests README has no '$WAITING_HEADING' section with entries"
[ "$fails" = 0 ] && echo "review2: all tests pass"
exit "$fails"
